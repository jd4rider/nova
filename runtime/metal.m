/*
 * nova-metal — a thin native host for the Nova engine renderer.
 *
 * Metal objects stay here; Nova owns the loop, ordering and lifetime decisions.
 * The FFI has no structs or pointers, so the boundary is Int handles, Ints,
 * strings and a polled running flag. There are no callbacks.
 *
 * The host owns exactly one session. `nova_metal_init` returns handle 1 or 0;
 * every other entry validates the handle. `nova_metal_offscreen` creates the
 * same resources without a window, and a bounded draw list renders into a
 * shared BGRA frame for nova-gui. A per-window handle table is only needed once
 * the editor can show multiple live viewports, and remains future work.
 *
 * The build compiles this file only when a program references nova_metal_
 * symbols (see examples/nova-tool/src/main.nova), so non-render programs never
 * link Metal.
 */

#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct {
    const char *ptr;
    int64_t len;
} nova_str;

/* Internal C view of the latest offscreen frame. GUI hosts read this through a
 * weak symbol; no pointer is ever exposed to Nova. */
typedef struct {
    const uint8_t *pixels;
    int64_t width;
    int64_t height;
    int64_t stride;
} NovaMetalFrameView;

#define NOVA_METAL_SESSION 1
#define NOVA_METAL_SCENE_MAX 64

static char nova_metal_error[1024];
static id<MTLDevice> nova_device = nil;
static id<MTLCommandQueue> nova_queue = nil;
static id<MTLRenderPipelineState> nova_pipeline = nil;
static id<MTLDepthStencilState> nova_depth_state = nil;
static id<MTLBuffer> nova_vertices = nil;
static id<MTLBuffer> nova_cube_vertices = nil;
static id<MTLBuffer> nova_lit_vertices = nil;
static id<MTLTexture> nova_texture = nil;
static int nova_geometry = 0; /* 0 quad, 1 colour cube, 2 textured lit cube */
/* Direction toward the directional light (xyz) and whether lighting is on
 * (w). The host converts the Q16.16 direction; the shader normalizes it. */
static float nova_light[4] = {0.45f, 0.85f, 0.55f, 0.0f};
/* Distance fog (ADR-NC-010): rgb is the colour the far geometry fades to and
 * w is the distance, in blocks, where it is fully fogged. w <= 0 disables it. */
static float nova_fog[4] = {0.0f, 0.0f, 0.0f, 0.0f};
/* Clear colour for the offscreen frame and the mesh pass. Nova sets it from
 * the time of day; the default matches the editor's dark viewport. */
static float nova_sky[4] = {0.05f, 0.06f, 0.08f, 1.0f};
/* Row-major Q16.16 MVP arrives as 16 Ints; this is its column-major float
 * form, ready for a Metal float4x4. Identity until Nova sets a camera. */
static float nova_mvp[16] = {
    1.0f, 0.0f, 0.0f, 0.0f,
    0.0f, 1.0f, 0.0f, 0.0f,
    0.0f, 0.0f, 1.0f, 0.0f,
    0.0f, 0.0f, 0.0f, 1.0f,
};
static NSWindow *nova_window = nil;
static MTKView *nova_view = nil;
static int nova_running = 0;
static int nova_ready = 0;
static int nova_offscreen = 0;
/* A bounded draw list lets the editor render several world entities with one
 * pipeline. Each entry is a row-major MVP already transposed for Metal. */
static int nova_scene_count = 0;
static float nova_scene_mvp[NOVA_METAL_SCENE_MAX][16];
/* Optional sprite-sheet texture for the editor draw list. When nil the list
 * samples nova_texture, so the lab and the 3D viewport are unchanged. */
static id<MTLTexture> nova_scene_texture = nil;
static char nova_scene_texture_key[512];
/* Per-draw UV rect as (u0, v0, du, dv) in normalized texture space. The
 * default full rect keeps the previous single-texture behaviour. */
static float nova_scene_uv[NOVA_METAL_SCENE_MAX][4];

/* Latest offscreen frame, composited by nova-gui. The readback buffer owns the
 * pixels; Nova only sees the GUI call and still passes Ints and strings. */
static id<MTLTexture> nova_frame_color = nil;
static id<MTLTexture> nova_frame_depth = nil;
static id<MTLBuffer> nova_frame_readback = nil;
static const uint8_t *nova_frame_pixels = NULL;
static int64_t nova_frame_width = 0;
static int64_t nova_frame_height = 0;
static int64_t nova_frame_stride = 0;
/* Accumulated camera input. Nova polls these deltas and clears them after a
 * frame; no event callback crosses the FFI. */
static int64_t nova_input_orbit_dx = 0;
static int64_t nova_input_orbit_dy = 0;
static int64_t nova_input_pan_dx = 0;
static int64_t nova_input_pan_dy = 0;
static int64_t nova_input_scroll = 0;

static void nova_metal_fail(NSString *message) {
    const char *text = message ? message.UTF8String : "unknown Metal error";
    if (!text) text = "unknown Metal error";
    snprintf(nova_metal_error, sizeof(nova_metal_error), "%s", text);
}

static nova_str nova_metal_copy(const char *text) {
    if (!text) text = "";
    size_t length = strlen(text);
    char *copy = (char *)malloc(length + 1);
    if (!copy) {
        nova_str empty = {"", 0};
        return empty;
    }
    memcpy(copy, text, length + 1);
    nova_str result = {copy, (int64_t)length};
    return result;
}

/* Vertex layout matches the shader below: float3 position, float2 UV,
 * float4 colour, float3 normal. Twelve floats is 48 bytes, so the packed
 * types in the shader have the same stride with no hidden padding. The colour
 * is a tint; the textured quad uses white, the colour cube uses per-face
 * colours, and the lit cube uses white plus per-face normals. */
typedef struct {
    float x;
    float y;
    float z;
    float u;
    float v;
    float r;
    float g;
    float b;
    float a;
    float nx;
    float ny;
    float nz;
} NovaMetalVertex;

/* Voxel mesh arena (ADR-NC-005). Nova writes vertices with scalar FFI calls;
 * the host owns one growable buffer and one draw range per chunk, so a frame is
 * one camera upload plus one draw per resident chunk. No pointers cross the
 * ABI, matching the existing session contract. */
#define NOVA_MESH_MAX_VERTICES 800000
#define NOVA_MESH_MAX_CHUNKS 2048
static NovaMetalVertex *nova_mesh_vertices = NULL;
static int nova_mesh_vertices_count = 0;
static int nova_mesh_active_start = 0;
static int nova_mesh_cursor = 0;
static int nova_mesh_active = 0;
static int nova_mesh_replacing = 0;
static int64_t nova_mesh_current_key = 0;
static int64_t nova_mesh_chunk_key[NOVA_MESH_MAX_CHUNKS];
static int nova_mesh_chunk_start[NOVA_MESH_MAX_CHUNKS];
static int nova_mesh_chunk_count[NOVA_MESH_MAX_CHUNKS];
static int nova_mesh_chunks = 0;
static id<MTLBuffer> nova_mesh_buffer = nil;
static int nova_mesh_buffer_capacity = 0;
static int nova_mesh_uploaded = 0;
static id<MTLTexture> nova_mesh_texture = nil;
static float nova_mesh_mvp[16] = {
    1.0f, 0.0f, 0.0f, 0.0f,
    0.0f, 1.0f, 0.0f, 0.0f,
    0.0f, 0.0f, 1.0f, 0.0f,
    0.0f, 0.0f, 0.0f, 1.0f,
};

#define NOVA_METAL_QUAD_VERTICES 6
#define NOVA_METAL_CUBE_VERTICES 36
#define NOVA_METAL_LIT_VERTICES 36

static const char *nova_metal_shader =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct VIn { packed_float3 pos; packed_float2 uv; packed_float4 colour; packed_float3 normal; };\n"
    "struct VOut { float4 position [[position]]; float2 uv; float4 colour; float3 normal; float view_depth; };\n"
    "vertex VOut nova_vertex(uint vid [[vertex_id]], constant VIn *verts [[buffer(0)]], constant float4x4 &mvp [[buffer(1)]], constant float4 &uv_rect [[buffer(2)]]) {\n"
    "    VOut out;\n"
    "    float4 clip = mvp * float4(float3(verts[vid].pos), 1.0);\n"
    "    out.view_depth = clip.w;\n"
    "    clip.z = clip.z * 0.5 + clip.w * 0.5;\n"
    "    out.position = clip;\n"
    "    out.uv = uv_rect.xy + float2(verts[vid].uv) * uv_rect.zw;\n"
    "    out.colour = float4(verts[vid].colour);\n"
    "    out.normal = float3(verts[vid].normal);\n"
    "    return out;\n"
    "}\n"
    "fragment float4 nova_fragment(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant float4 &light [[buffer(0)]], constant float4 &fog [[buffer(1)]]) {\n"
    "    constexpr sampler s(address::clamp_to_edge, filter::linear);\n"
    "    float4 base = in.colour * tex.sample(s, in.uv);\n"
    "    if (light.w > 0.5) {\n"
    "        float3 n = normalize(in.normal);\n"
    "        float3 l = normalize(light.xyz);\n"
    "        float diffuse = max(dot(n, l), 0.0);\n"
    "        base.rgb = base.rgb * (0.30 + 0.70 * diffuse);\n"
    "    }\n"
    "    if (fog.w > 0.0) {\n"
    "        float start = fog.w * 0.55;\n"
    "        float t = clamp((in.view_depth - start) / max(fog.w - start, 1.0), 0.0, 1.0);\n"
    "        base.rgb = mix(base.rgb, fog.rgb, t * t);\n"
    "    }\n"
    "    return base;\n"
    "}\n";

@interface NovaMetalView : MTKView
@end

@implementation NovaMetalView
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)isOpaque {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    (void)event;
    [self.window makeFirstResponder:self];
}
- (void)rightMouseDown:(NSEvent *)event {
    (void)event;
    [self.window makeFirstResponder:self];
}
- (void)mouseDragged:(NSEvent *)event {
    int64_t dx = (int64_t)llround(event.deltaX);
    int64_t dy = (int64_t)llround(event.deltaY);
    if (event.modifierFlags & NSEventModifierFlagShift) {
        nova_input_pan_dx += dx;
        nova_input_pan_dy += dy;
    } else {
        nova_input_orbit_dx += dx;
        nova_input_orbit_dy += dy;
    }
}
- (void)rightMouseDragged:(NSEvent *)event {
    nova_input_pan_dx += (int64_t)llround(event.deltaX);
    nova_input_pan_dy += (int64_t)llround(event.deltaY);
}
- (void)scrollWheel:(NSEvent *)event {
    nova_input_scroll += (int64_t)llround(event.scrollingDeltaY);
}
@end

@interface NovaMetalRenderer : NSObject <MTKViewDelegate>
@end

static id<MTLBuffer> nova_metal_vertex_buffer(void) {
    if (nova_geometry == 2) return nova_lit_vertices;
    if (nova_geometry == 1) return nova_cube_vertices;
    return nova_vertices;
}

static int nova_metal_vertex_count(void) {
    if (nova_geometry == 2) return NOVA_METAL_LIT_VERTICES;
    if (nova_geometry == 1) return NOVA_METAL_CUBE_VERTICES;
    return NOVA_METAL_QUAD_VERTICES;
}

/* Shared by the MTKView and offscreen paths. The editor fills a draw list; the
 * Metal lab leaves it empty and keeps its single stored MVP. */
static void nova_metal_encode_draws(id<MTLRenderCommandEncoder> encoder) {
    [encoder setRenderPipelineState:nova_pipeline];
    [encoder setDepthStencilState:nova_depth_state];
    [encoder setVertexBuffer:nova_metal_vertex_buffer() offset:0 atIndex:0];
    [encoder setFragmentTexture:nova_texture atIndex:0];
    [encoder setFragmentBytes:nova_light length:sizeof(nova_light) atIndex:0];
    [encoder setFragmentBytes:nova_fog length:sizeof(nova_fog) atIndex:1];
    if (nova_mesh_buffer && nova_mesh_chunks > 0) {
        float full_mesh_uv[4] = {0.0f, 0.0f, 1.0f, 1.0f};
        [encoder setVertexBuffer:nova_mesh_buffer offset:0 atIndex:0];
        [encoder setFragmentTexture:(nova_mesh_texture ? nova_mesh_texture : nova_texture)
                            atIndex:0];
        [encoder setVertexBytes:nova_mesh_mvp length:sizeof(nova_mesh_mvp) atIndex:1];
        [encoder setVertexBytes:full_mesh_uv length:sizeof(full_mesh_uv) atIndex:2];
        int chunk = 0;
        while (chunk < nova_mesh_chunks) {
            if (nova_mesh_chunk_count[chunk] > 0) {
                [encoder drawPrimitives:MTLPrimitiveTypeTriangle
                            vertexStart:(NSUInteger)nova_mesh_chunk_start[chunk]
                            vertexCount:(NSUInteger)nova_mesh_chunk_count[chunk]];
            }
            chunk++;
        }
        [encoder setVertexBuffer:nova_metal_vertex_buffer() offset:0 atIndex:0];
    }
    if (nova_scene_count > 0) {
        [encoder setFragmentTexture:(nova_scene_texture ? nova_scene_texture : nova_texture)
                            atIndex:0];
        int index = 0;
        while (index < nova_scene_count) {
            [encoder setVertexBytes:nova_scene_mvp[index]
                             length:sizeof(nova_scene_mvp[index])
                            atIndex:1];
            [encoder setVertexBytes:nova_scene_uv[index]
                             length:sizeof(nova_scene_uv[index])
                            atIndex:2];
            [encoder drawPrimitives:MTLPrimitiveTypeTriangle
                        vertexStart:0
                        vertexCount:nova_metal_vertex_count()];
            index++;
        }
        return;
    }
    if (nova_offscreen) return;
    float full_uv[4] = {0.0f, 0.0f, 1.0f, 1.0f};
    [encoder setVertexBytes:full_uv length:sizeof(full_uv) atIndex:2];
    [encoder setVertexBytes:nova_mvp length:sizeof(nova_mvp) atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle
                vertexStart:0
                vertexCount:nova_metal_vertex_count()];
}

@implementation NovaMetalRenderer

/* MTKView owns drawable acquisition and presentation. Doing that by hand
 * returns the same drawable after it was already presented, which Metal
 * rejects. The delegate renders exactly one frame per `[view draw]`. */
- (void)drawInMTKView:(MTKView *)view {
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!pass || !drawable) return;
    id<MTLCommandBuffer> buffer = [nova_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    nova_metal_encode_draws(encoder);
    [encoder endEncoding];
    [buffer presentDrawable:drawable];
    [buffer commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    (void)view;
    (void)size;
}

@end

static NovaMetalRenderer *nova_renderer = nil;

@interface NovaMetalDelegate : NSObject <NSWindowDelegate, NSApplicationDelegate>
@end

@implementation NovaMetalDelegate
- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    nova_running = 0;
    return NO;
}
- (BOOL)applicationShouldSaveApplicationState:(NSApplication *)sender {
    (void)sender;
    return NO;
}
- (BOOL)applicationShouldRestoreApplicationState:(NSApplication *)sender {
    (void)sender;
    return NO;
}
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    (void)app;
    return YES;
}
@end

static NovaMetalDelegate *nova_delegate = nil;

static void nova_metal_build_menu(void) {
    NSMenu *bar = [[NSMenu alloc] init];
    NSMenuItem *app_item = [[NSMenuItem alloc] init];
    [bar addItem:app_item];
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"Nova"];
    [app addItemWithTitle:@"Quit Nova Metal Lab"
                  action:@selector(terminate:)
           keyEquivalent:@"q"];
    app_item.submenu = app;
    [NSApp setMainMenu:bar];
}

static int nova_metal_build_pipeline(void) {
    NSError *error = nil;
    id<MTLLibrary> library = [nova_device newLibraryWithSource:[NSString stringWithUTF8String:nova_metal_shader]
                                                       options:nil
                                                         error:&error];
    if (!library) {
        nova_metal_fail(error.localizedDescription ?: @"shader compilation failed");
        return 0;
    }
    id<MTLFunction> vertex = [library newFunctionWithName:@"nova_vertex"];
    id<MTLFunction> fragment = [library newFunctionWithName:@"nova_fragment"];
    if (!vertex || !fragment) {
        nova_metal_fail(@"shader entry points are missing");
        return 0;
    }
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = vertex;
    descriptor.fragmentFunction = fragment;
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    descriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    nova_pipeline = [nova_device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!nova_pipeline) {
        nova_metal_fail(error.localizedDescription ?: @"pipeline creation failed");
        return 0;
    }

    MTLDepthStencilDescriptor *depth = [[MTLDepthStencilDescriptor alloc] init];
    depth.depthCompareFunction = MTLCompareFunctionLess;
    depth.depthWriteEnabled = YES;
    nova_depth_state = [nova_device newDepthStencilStateWithDescriptor:depth];
    if (!nova_depth_state) {
        nova_metal_fail(@"could not create the depth state");
        return 0;
    }
    return 1;
}

/* Caller must ensure width and height are positive. */
static void nova_metal_render_pass(MTLRenderPassDescriptor *pass, int draw_triangle) {
    id<MTLCommandBuffer> buffer = [nova_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    if (draw_triangle) {
        nova_metal_encode_draws(encoder);
    }
    [encoder endEncoding];
    [buffer commit];
    [buffer waitUntilCompleted];
}

/* Decodes one PNG with ImageIO into a BGRA8 texture. A CGBitmapContext keeps
 * the image's first row at scanline 0, which is Metal's texture row 0, so the
 * upload needs no extra flip: UV (0,0) is the image's top-left. Returns 1 on
 * success. */
static int nova_metal_decode_texture(NSURL *url, id<MTLTexture> *out) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) {
        nova_metal_fail(@"texture: could not open the PNG path");
        return 0;
    }
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (!image) {
        nova_metal_fail(@"texture: could not decode the PNG");
        return 0;
    }
    size_t width = CGImageGetWidth(image);
    size_t height = CGImageGetHeight(image);
    if (width == 0 || height == 0 || width > 8192 || height > 8192) {
        CGImageRelease(image);
        nova_metal_fail(@"texture: PNG size is unsupported");
        return 0;
    }

    size_t bytes_per_row = width * 4;
    void *pixels = calloc(bytes_per_row, height);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = (pixels && space)
        ? CGBitmapContextCreate(pixels, width, height, 8, bytes_per_row, space,
                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little)
        : NULL;
    if (!context) {
        if (space) CGColorSpaceRelease(space);
        free(pixels);
        CGImageRelease(image);
        nova_metal_fail(@"could not allocate the texture bitmap");
        return 0;
    }
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, (CGFloat)width, (CGFloat)height), image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CGImageRelease(image);

    MTLTextureDescriptor *descriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                           width:width
                                                          height:height
                                                       mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [nova_device newTextureWithDescriptor:descriptor];
    if (!texture) {
        free(pixels);
        nova_metal_fail(@"could not create the texture");
        return 0;
    }
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height)
               mipmapLevel:0
                 withBytes:pixels
               bytesPerRow:bytes_per_row];
    free(pixels);
    *out = texture;
    return 1;
}

/* Loads a PNG into the single texture slot. The ABI stays an Int handle, a
 * path and a 0/1 result; no Metal object or pointer crosses the boundary. */
int64_t nova_metal_texture(int64_t handle, nova_str path) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    if (!path.ptr || path.len <= 0) {
        nova_metal_fail(@"texture needs a file path");
        return 0;
    }
    @autoreleasepool {
        NSString *file_path = [[NSString alloc] initWithBytes:path.ptr
                                                       length:(NSUInteger)path.len
                                                     encoding:NSUTF8StringEncoding];
        if (!file_path) {
            nova_metal_fail(@"texture path is not valid UTF-8");
            return 0;
        }
        id<MTLTexture> texture = nil;
        if (!nova_metal_decode_texture([NSURL fileURLWithPath:file_path], &texture)) return 0;
        nova_texture = texture;
        return 1;
    }
}

/* Loads a PNG sprite sheet for the editor draw list only. The path is cached,
 * so the editor can bind it every frame without decoding the PNG again. An
 * empty path clears the slot and falls back to the lab texture. */
int64_t nova_metal_scene_texture(int64_t handle, nova_str path) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    @autoreleasepool {
        if (!path.ptr || path.len <= 0) {
            nova_scene_texture = nil;
            nova_scene_texture_key[0] = '\0';
            return 1;
        }
        if (path.len >= (int64_t)sizeof(nova_scene_texture_key)) {
            nova_metal_fail(@"scene texture path is too long");
            return 0;
        }
        char key[512];
        memcpy(key, path.ptr, (size_t)path.len);
        key[path.len] = '\0';
        if (nova_scene_texture && strcmp(key, nova_scene_texture_key) == 0) return 1;
        NSString *file_path = [[NSString alloc] initWithBytes:path.ptr
                                                       length:(NSUInteger)path.len
                                                     encoding:NSUTF8StringEncoding];
        if (!file_path) {
            nova_metal_fail(@"scene texture path is not valid UTF-8");
            return 0;
        }
        id<MTLTexture> texture = nil;
        if (!nova_metal_decode_texture([NSURL fileURLWithPath:file_path], &texture)) return 0;
        nova_scene_texture = texture;
        memcpy(nova_scene_texture_key, key, (size_t)path.len + 1);
    }
    return 1;
}

/* A four-quadrant checker built into the host, so Studio does not depend on a
 * working directory or a bundled asset to show a lit textured cube. The same
 * colour values as assets/checker.png keep the lab and Studio visually
 * comparable. */
int64_t nova_metal_texture_checker(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    @autoreleasepool {
        const NSUInteger size = 64;
        uint32_t pixels[64 * 64];
        NSUInteger y = 0;
        while (y < size) {
            NSUInteger x = 0;
            while (x < size) {
                uint32_t colour = 0xFFA50000u; /* red */
                if (x >= size / 2 && y < size / 2) colour = 0xFF00A500u; /* green */
                if (x < size / 2 && y >= size / 2) colour = 0xFF0000A5u; /* blue */
                if (x >= size / 2 && y >= size / 2) colour = 0xFFA5A500u; /* yellow */
                pixels[y * size + x] = colour;
                x++;
            }
            y++;
        }
        MTLTextureDescriptor *descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:size
                                                              height:size
                                                           mipmapped:NO];
        descriptor.usage = MTLTextureUsageShaderRead;
        descriptor.storageMode = MTLStorageModeShared;
        id<MTLTexture> texture = [nova_device newTextureWithDescriptor:descriptor];
        if (!texture) {
            nova_metal_fail(@"could not create the checker texture");
            return 0;
        }
        [texture replaceRegion:MTLRegionMake2D(0, 0, size, size)
                   mipmapLevel:0
                     withBytes:pixels
                   bytesPerRow:size * 4];
        nova_texture = texture;
    }
    return 1;
}

/* Eight material cells built into the host, so the 3D workspace draws objects
 * with surfaces instead of the debug checker. 4x2 cells of 64 px: steel, wood,
 * stone, gold, red, green and blue plastic, and a pale emissive. Each cell has
 * grain and a lit top edge, which reads as a material under the lit cube pass. */
static id<MTLTexture> nova_material_texture = nil;

static uint32_t nova_material_shade(uint32_t base, NSUInteger x, NSUInteger y, NSUInteger cell_y) {
    int r = (int)((base >> 16) & 0xFFu);
    int g = (int)((base >> 8) & 0xFFu);
    int b = (int)(base & 0xFFu);
    int grain = (int)(((x * 7 + y * 13) % 17)) - 8;
    int edge = cell_y < 3 ? 24 : 0;
    r = (r * (255 + grain)) / 255 + edge;
    g = (g * (255 + grain)) / 255 + edge;
    b = (b * (255 + grain)) / 255 + edge;
    if (r > 255) r = 255;
    if (g > 255) g = 255;
    if (b > 255) b = 255;
    return 0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

static id<MTLTexture> nova_material_sheet(void) {
    if (nova_material_texture) return nova_material_texture;
    const NSUInteger width = 256;
    const NSUInteger height = 128;
    const NSUInteger cell = 64;
    static uint32_t pixels[256 * 128];
    const uint32_t materials[8] = {
        0xFFB0B4B8u, /* steel */
        0xFF8B5A2Bu, /* wood */
        0xFF7A7A72u, /* stone */
        0xFFD4AF37u, /* gold */
        0xFFC0392Bu, /* red plastic */
        0xFF27AE60u, /* green plastic */
        0xFF2E86DEu, /* blue plastic */
        0xFFF2F2F2u, /* pale emissive */
    };
    NSUInteger i = 0;
    while (i < 8) {
        NSUInteger cx = (i % 4) * cell;
        NSUInteger cy = (i / 4) * cell;
        NSUInteger y = 0;
        while (y < cell) {
            NSUInteger x = 0;
            while (x < cell) {
                pixels[(cy + y) * width + cx + x] = nova_material_shade(materials[i], x, y, y);
                x++;
            }
            y++;
        }
        i++;
    }
    MTLTextureDescriptor *descriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                           width:width
                                                          height:height
                                                       mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [nova_device newTextureWithDescriptor:descriptor];
    if (!texture) {
        nova_metal_fail(@"could not create the material texture");
        return nil;
    }
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height)
               mipmapLevel:0
                 withBytes:pixels
               bytesPerRow:width * 4];
    nova_material_texture = texture;
    return texture;
}

/* Binds the material sheet as the scene texture, so every 3D draw can pick a
 * cell with nova_scene_add_cell instead of sampling the checker. */
int64_t nova_metal_scene_texture_materials(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    @autoreleasepool {
        id<MTLTexture> texture = nova_material_sheet();
        if (!texture) return 0;
        nova_scene_texture = texture;
        nova_scene_texture_key[0] = '\0';
    }
    return 1;
}

/* Binds the same eight-cell material sheet to the mesh pass, so an imported
 * model samples its material cell at every vertex and lights like the boxes.
 * The pass keeps the model's own buffer; only the sampled surface changes. */
int64_t nova_metal_mesh_texture_materials(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    @autoreleasepool {
        id<MTLTexture> texture = nova_material_sheet();
        if (!texture) return 0;
        nova_mesh_texture = texture;
    }
    return 1;
}

/* A four-cell sprite sheet built into the host, so the installed Studio draws
 * real atlas cells without a bundled PNG. It matches `atlas_builtin_text`:
 * 128x32 with 32 px cells ordered paddle, brick, ball, crate. Each cell has a
 * checker, a dark border and a highlight bar so a wrong UV rect is visible. */
int64_t nova_metal_scene_texture_sprites(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    @autoreleasepool {
        const NSUInteger width = 128;
        const NSUInteger height = 32;
        uint32_t pixels[128 * 32];
        const int base[4][3] = {
            {74, 138, 222},   /* paddle */
            {208, 104, 64},   /* brick */
            {238, 204, 86},   /* ball */
            {104, 186, 124},  /* crate */
        };
        NSUInteger cell = 0;
        while (cell < 4) {
            NSUInteger y = 0;
            while (y < 32) {
                NSUInteger x = 0;
                while (x < 32) {
                    int shade = ((x / 4 + y / 4) % 2 == 0) ? 100 : 78;
                    if (x < 2 || y < 2 || x > 29 || y > 29) shade = 55;
                    if (y >= 5 && y <= 8) shade = 128;
                    int r = base[cell][0] * shade / 100;
                    int g = base[cell][1] * shade / 100;
                    int b = base[cell][2] * shade / 100;
                    if (r > 255) r = 255;
                    if (g > 255) g = 255;
                    if (b > 255) b = 255;
                    pixels[y * width + cell * 32 + x] =
                        0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
                    x++;
                }
                y++;
            }
            cell++;
        }
        MTLTextureDescriptor *descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:width
                                                              height:height
                                                           mipmapped:NO];
        descriptor.usage = MTLTextureUsageShaderRead;
        descriptor.storageMode = MTLStorageModeShared;
        id<MTLTexture> texture = [nova_device newTextureWithDescriptor:descriptor];
        if (!texture) {
            nova_metal_fail(@"could not create the sprite sheet texture");
            return 0;
        }
        [texture replaceRegion:MTLRegionMake2D(0, 0, width, height)
                   mipmapLevel:0
                     withBytes:pixels
                   bytesPerRow:width * 4];
        nova_scene_texture = texture;
        snprintf(nova_scene_texture_key, sizeof(nova_scene_texture_key), "<builtin-sprites>");
    }
    return 1;
}

/* Selects the quad (0), colour cube (1) or textured lit cube (2). All three
 * buffers exist from init, so the switch is one Int and cannot fail after
 * validating the handle. */
int64_t nova_metal_geometry(int64_t handle, int64_t kind) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (kind == 0) {
        nova_geometry = 0;
        return 1;
    }
    if (kind == 1) {
        nova_geometry = 1;
        return 1;
    }
    if (kind == 2) {
        nova_geometry = 2;
        return 1;
    }
    nova_metal_fail(@"geometry must be 0 (quad), 1 (cube) or 2 (lit cube)");
    return 0;
}

/* Enables or disables the directional light and sets its direction toward the
 * light. x, y and z are Q16.16; the shader normalizes them. Lighting defaults
 * off, so the unlit quad and colour cube keep their previous appearance. */
int64_t nova_metal_light(int64_t handle, int64_t enabled, int64_t x, int64_t y, int64_t z) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (enabled && x == 0 && y == 0 && z == 0) {
        nova_metal_fail(@"light direction must not be zero");
        return 0;
    }
    nova_light[0] = (float)((double)x / 65536.0);
    nova_light[1] = (float)((double)y / 65536.0);
    nova_light[2] = (float)((double)z / 65536.0);
    nova_light[3] = enabled ? 1.0f : 0.0f;
    return 1;
}

/* Accepts the 16 row-major Q16.16 cells of model-view-projection. They are
 * transposed into Metal's column-major float4x4, so the shader's `mvp * p`
 * matches math.nova's row-major matrix product. */
static void nova_metal_store_mvp(float *destination, const int64_t cells[16]) {
    int row = 0;
    while (row < 4) {
        int column = 0;
        while (column < 4) {
            destination[column * 4 + row] =
                (float)((double)cells[row * 4 + column] / 65536.0);
            column++;
        }
        row++;
    }
}

int64_t nova_metal_mvp(int64_t handle,
                       int64_t m00, int64_t m01, int64_t m02, int64_t m03,
                       int64_t m10, int64_t m11, int64_t m12, int64_t m13,
                       int64_t m20, int64_t m21, int64_t m22, int64_t m23,
                       int64_t m30, int64_t m31, int64_t m32, int64_t m33) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    int64_t cells[16] = {
        m00, m01, m02, m03,
        m10, m11, m12, m13,
        m20, m21, m22, m23,
        m30, m31, m32, m33,
    };
    nova_metal_store_mvp(nova_mvp, cells);
    return 1;
}

/* Bounded draw list for the editor. Each call stores one model-view-projection
 * matrix; the host performs no scene traversal and receives no pointers. */
void nova_metal_scene_clear(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return;
    nova_scene_count = 0;
}

/* Clears the sprite-sheet slot so the draw list samples the lab texture again;
 * used when the editor leaves the 2D workspace. */
void nova_metal_scene_texture_clear(int64_t handle) {
    if (handle != NOVA_METAL_SESSION) return;
    nova_scene_texture = nil;
    nova_scene_texture_key[0] = '\0';
}

int64_t nova_metal_scene_add(int64_t handle,
                             int64_t m00, int64_t m01, int64_t m02, int64_t m03,
                             int64_t m10, int64_t m11, int64_t m12, int64_t m13,
                             int64_t m20, int64_t m21, int64_t m22, int64_t m23,
                             int64_t m30, int64_t m31, int64_t m32, int64_t m33) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (nova_scene_count >= NOVA_METAL_SCENE_MAX) {
        nova_metal_fail(@"scene draw list is full");
        return 0;
    }
    int64_t cells[16] = {
        m00, m01, m02, m03,
        m10, m11, m12, m13,
        m20, m21, m22, m23,
        m30, m31, m32, m33,
    };
    nova_metal_store_mvp(nova_scene_mvp[nova_scene_count], cells);
    nova_scene_uv[nova_scene_count][0] = 0.0f;
    nova_scene_uv[nova_scene_count][1] = 0.0f;
    nova_scene_uv[nova_scene_count][2] = 1.0f;
    nova_scene_uv[nova_scene_count][3] = 1.0f;
    nova_scene_count++;
    return 1;
}

/* Adds one draw with a sprite-atlas cell rect. The four UV values are Q16.16
 * in [0, 65536]; the host converts them to the normalized (u0, v0, du, dv)
 * the vertex shader applies to the mesh's own UVs. */
int64_t nova_metal_scene_add_cell(int64_t handle,
                                  int64_t m00, int64_t m01, int64_t m02, int64_t m03,
                                  int64_t m10, int64_t m11, int64_t m12, int64_t m13,
                                  int64_t m20, int64_t m21, int64_t m22, int64_t m23,
                                  int64_t m30, int64_t m31, int64_t m32, int64_t m33,
                                  int64_t u0, int64_t v0, int64_t u1, int64_t v1) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (nova_scene_count >= NOVA_METAL_SCENE_MAX) {
        nova_metal_fail(@"scene draw list is full");
        return 0;
    }
    if (u1 <= u0 || v1 <= v0) {
        nova_metal_fail(@"sprite cell rect is empty");
        return 0;
    }
    int64_t cells[16] = {
        m00, m01, m02, m03,
        m10, m11, m12, m13,
        m20, m21, m22, m23,
        m30, m31, m32, m33,
    };
    nova_metal_store_mvp(nova_scene_mvp[nova_scene_count], cells);
    nova_scene_uv[nova_scene_count][0] = (float)((double)u0 / 65536.0);
    nova_scene_uv[nova_scene_count][1] = (float)((double)v0 / 65536.0);
    nova_scene_uv[nova_scene_count][2] = (float)((double)(u1 - u0) / 65536.0);
    nova_scene_uv[nova_scene_count][3] = (float)((double)(v1 - v0) / 65536.0);
    nova_scene_count++;
    return 1;
}

/* ---------- voxel mesh arena ---------- */

/* Starts a full mesh rebuild: drops every chunk range and the vertex cursor.
 * The arena memory and the GPU buffer are reused. */
int64_t nova_metal_sky(int64_t handle, int64_t red, int64_t green, int64_t blue) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (red < 0) red = 0;
    if (red > 255) red = 255;
    if (green < 0) green = 0;
    if (green > 255) green = 255;
    if (blue < 0) blue = 0;
    if (blue > 255) blue = 255;
    nova_sky[0] = (float)red / 255.0f;
    nova_sky[1] = (float)green / 255.0f;
    nova_sky[2] = (float)blue / 255.0f;
    nova_sky[3] = 1.0f;
    return 1;
}

/* Distance fade. `end` is Q16.16 blocks; 0 disables fog. */
int64_t nova_metal_fog(int64_t handle, int64_t red, int64_t green, int64_t blue, int64_t end) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (red < 0) red = 0;
    if (red > 255) red = 255;
    if (green < 0) green = 0;
    if (green > 255) green = 255;
    if (blue < 0) blue = 0;
    if (blue > 255) blue = 255;
    if (end < 0) end = 0;
    nova_fog[0] = (float)red / 255.0f;
    nova_fog[1] = (float)green / 255.0f;
    nova_fog[2] = (float)blue / 255.0f;
    nova_fog[3] = (float)((double)end / 65536.0);
    return 1;
}

int64_t nova_metal_mesh_begin(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    nova_mesh_vertices_count = 0;
    nova_mesh_chunks = 0;
    nova_mesh_active = 0;
    nova_mesh_uploaded = 0;
    return 1;
}

int64_t nova_metal_mesh_chunk_begin(int64_t handle, int64_t key, int64_t expected) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (nova_mesh_active) {
        nova_metal_fail(@"mesh chunk began inside another chunk");
        return 0;
    }
    if (expected < 0 || expected > NOVA_MESH_MAX_VERTICES) return 0;
    if (!nova_mesh_vertices) {
        nova_mesh_vertices = (NovaMetalVertex *)calloc(NOVA_MESH_MAX_VERTICES, sizeof(NovaMetalVertex));
        if (!nova_mesh_vertices) {
            nova_metal_fail(@"could not allocate the mesh arena");
            return 0;
        }
    }
    int existing = -1;
    int chunk = 0;
    while (chunk < nova_mesh_chunks) {
        if (nova_mesh_chunk_key[chunk] == key) existing = chunk;
        chunk++;
    }
    nova_mesh_active = 1;
    nova_mesh_current_key = key;
    nova_mesh_replacing = 0;
    /* Reuse the old range when the new mesh fits; otherwise append at the end
     * and drop the old range. The caller passes the exact vertex count, so the
     * host never has to guess or move data. */
    if (existing >= 0 && expected <= nova_mesh_chunk_count[existing]) {
        nova_mesh_active_start = nova_mesh_chunk_start[existing];
        nova_mesh_cursor = nova_mesh_active_start;
        nova_mesh_replacing = 1;
    } else {
        if (existing >= 0) {
            nova_mesh_chunk_count[existing] = 0;
            nova_mesh_active_start = nova_mesh_vertices_count;
            nova_mesh_cursor = nova_mesh_active_start;
            if (nova_mesh_cursor + expected > NOVA_MESH_MAX_VERTICES) {
                nova_mesh_active = 0;
                nova_metal_fail(@"mesh arena is full; rebuild the mesh");
                return 0;
            }
        } else {
            if (nova_mesh_chunks >= NOVA_MESH_MAX_CHUNKS) {
                nova_mesh_active = 0;
                nova_metal_fail(@"mesh chunk list is full");
                return 0;
            }
            nova_mesh_active_start = nova_mesh_vertices_count;
            nova_mesh_cursor = nova_mesh_active_start;
            if (nova_mesh_cursor + expected > NOVA_MESH_MAX_VERTICES) {
                nova_mesh_active = 0;
                nova_metal_fail(@"mesh arena is full; rebuild the mesh");
                return 0;
            }
        }
    }
    return 1;
}

/* Appends one vertex. Position, UV and normal are Q16.16; the colour is a
 * Q16.16 shade multiplied into the sampled texel. */
int64_t nova_metal_mesh_vertex(int64_t handle,
                               int64_t x, int64_t y, int64_t z,
                               int64_t u, int64_t v,
                               int64_t r, int64_t g, int64_t b, int64_t a,
                               int64_t nx, int64_t ny, int64_t nz) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_mesh_active) return 0;
    if (nova_mesh_cursor >= NOVA_MESH_MAX_VERTICES) return 0;
    NovaMetalVertex *vert = &nova_mesh_vertices[nova_mesh_cursor++];
    if (nova_mesh_cursor > nova_mesh_vertices_count) nova_mesh_vertices_count = nova_mesh_cursor;
    vert->x = (float)((double)x / 65536.0);
    vert->y = (float)((double)y / 65536.0);
    vert->z = (float)((double)z / 65536.0);
    vert->u = (float)((double)u / 65536.0);
    vert->v = (float)((double)v / 65536.0);
    vert->r = (float)((double)r / 65536.0);
    vert->g = (float)((double)g / 65536.0);
    vert->b = (float)((double)b / 65536.0);
    vert->a = (float)((double)a / 65536.0);
    vert->nx = (float)((double)nx / 65536.0);
    vert->ny = (float)((double)ny / 65536.0);
    vert->nz = (float)((double)nz / 65536.0);
    return 1;
}

int64_t nova_metal_mesh_chunk_end(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_mesh_active) return 0;
    int new_count = nova_mesh_cursor - nova_mesh_active_start;
    int existing = -1;
    int chunk = 0;
    while (chunk < nova_mesh_chunks) {
        if (nova_mesh_chunk_key[chunk] == nova_mesh_current_key) existing = chunk;
        chunk++;
    }
    if (existing >= 0) {
        nova_mesh_chunk_start[existing] = nova_mesh_active_start;
        nova_mesh_chunk_count[existing] = new_count;
    } else if (nova_mesh_chunks < NOVA_MESH_MAX_CHUNKS) {
        nova_mesh_chunk_key[nova_mesh_chunks] = nova_mesh_current_key;
        nova_mesh_chunk_start[nova_mesh_chunks] = nova_mesh_active_start;
        nova_mesh_chunk_count[nova_mesh_chunks] = new_count;
        nova_mesh_chunks++;
    }
    nova_mesh_active = 0;
    nova_mesh_replacing = 0;
    nova_mesh_uploaded = 0;
    return 1;
}

/* Copies the CPU arena to a Shared MTLBuffer, reusing the previous allocation
 * when it is big enough. Returns 1 when a draw list is ready. */
int64_t nova_metal_mesh_commit(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (nova_mesh_active) {
        nova_metal_fail(@"mesh commit inside an open chunk");
        return 0;
    }
    if (nova_mesh_vertices_count == 0) {
        nova_mesh_buffer = nil;
        nova_mesh_buffer_capacity = 0;
        nova_mesh_uploaded = 1;
        return 1;
    }
    size_t needed = (size_t)nova_mesh_vertices_count * sizeof(NovaMetalVertex);
    if (!nova_mesh_buffer || nova_mesh_buffer_capacity < nova_mesh_vertices_count) {
        nova_mesh_buffer = [nova_device newBufferWithLength:needed
                                                    options:MTLResourceStorageModeShared];
        if (!nova_mesh_buffer) {
            nova_metal_fail(@"could not create the mesh vertex buffer");
            return 0;
        }
        nova_mesh_buffer_capacity = nova_mesh_vertices_count;
    }
    memcpy(nova_mesh_buffer.contents, nova_mesh_vertices, needed);
    nova_mesh_uploaded = 1;
    return 1;
}

/* Copies one chunk's range from the CPU arena into the shared vertex buffer
 * after it was rewritten in place. The arena is already on the GPU, so a
 * per-frame viewmodel (or any small animated chunk) does not need a full
 * commit and its whole-arena copy. */
int64_t nova_metal_mesh_chunk_upload(int64_t handle, int64_t key) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (nova_mesh_active || !nova_mesh_buffer || !nova_mesh_vertices) return 0;
    int chunk = 0;
    while (chunk < nova_mesh_chunks) {
        if (nova_mesh_chunk_key[chunk] == key) {
            int start = nova_mesh_chunk_start[chunk];
            int count = nova_mesh_chunk_count[chunk];
            if (count <= 0 || start < 0) return 0;
            if (start + count > nova_mesh_buffer_capacity) return 0;
            memcpy((char *)nova_mesh_buffer.contents + (size_t)start * sizeof(NovaMetalVertex),
                   nova_mesh_vertices + start,
                   (size_t)count * sizeof(NovaMetalVertex));
            nova_mesh_uploaded = 1;
            return 1;
        }
        chunk++;
    }
    return 0;
}

/* Removes a chunk's mesh from the draw list (streaming unload). */
int64_t nova_metal_mesh_chunk_drop(int64_t handle, int64_t key) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    int chunk = 0;
    while (chunk < nova_mesh_chunks) {
        if (nova_mesh_chunk_key[chunk] == key) {
            nova_mesh_chunk_count[chunk] = 0;
            nova_mesh_uploaded = 0;
            return 1;
        }
        chunk++;
    }
    return 0;
}

/* Sets the camera matrix used by every mesh draw. The vertices are already in
 * world space, so one MVP covers the whole chunk set. */
int64_t nova_metal_mesh_camera(int64_t handle,
                               int64_t m00, int64_t m01, int64_t m02, int64_t m03,
                               int64_t m10, int64_t m11, int64_t m12, int64_t m13,
                               int64_t m20, int64_t m21, int64_t m22, int64_t m23,
                               int64_t m30, int64_t m31, int64_t m32, int64_t m33) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    int64_t cells[16] = {
        m00, m01, m02, m03,
        m10, m11, m12, m13,
        m20, m21, m22, m23,
        m30, m31, m32, m33,
    };
    nova_metal_store_mvp(nova_mesh_mvp, cells);
    return 1;
}

int64_t nova_metal_mesh_texture(int64_t handle, nova_str path) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (!path.ptr || path.len <= 0) {
        nova_mesh_texture = nil;
        return 1;
    }
    NSString *file_path = [[NSString alloc] initWithBytes:path.ptr
                                                   length:(NSUInteger)path.len
                                                 encoding:NSUTF8StringEncoding];
    if (!file_path) {
        nova_metal_fail(@"mesh texture path is not valid UTF-8");
        return 0;
    }
    id<MTLTexture> texture = nil;
    if (!nova_metal_decode_texture([NSURL fileURLWithPath:file_path], &texture)) return 0;
    nova_mesh_texture = texture;
    return 1;
}

int64_t nova_metal_mesh_info(int64_t handle, int64_t field) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (field == 0) return nova_mesh_vertices_count;
    if (field == 1) return nova_mesh_chunks;
    if (field == 2) return nova_mesh_uploaded;
    if (field == 3) return nova_mesh_buffer_capacity;
    return 0;
}

void nova_metal_mesh_reset(int64_t handle) {
    if (handle != NOVA_METAL_SESSION) return;
    nova_mesh_vertices_count = 0;
    nova_mesh_chunks = 0;
    nova_mesh_active = 0;
    nova_mesh_uploaded = 0;
    nova_mesh_buffer = nil;
    nova_mesh_buffer_capacity = 0;
    nova_mesh_texture = nil;
}

int64_t nova_metal_init(nova_str title, int64_t width, int64_t height) {
    @autoreleasepool {
        if (nova_ready) return NOVA_METAL_SESSION;
        if (width < 64) width = 64;
        if (height < 64) height = 64;
        nova_metal_error[0] = '\0';
        nova_geometry = 0;
        nova_input_orbit_dx = 0;
        nova_input_orbit_dy = 0;
        nova_input_pan_dx = 0;
        nova_input_pan_dy = 0;
        nova_input_scroll = 0;
        nova_light[0] = 0.45f;
        nova_light[1] = 0.85f;
        nova_light[2] = 0.55f;
        nova_light[3] = 0.0f;
        nova_fog[0] = 0.0f;
        nova_fog[1] = 0.0f;
        nova_fog[2] = 0.0f;
        nova_fog[3] = 0.0f;
        int axis = 0;
        while (axis < 16) {
            nova_mvp[axis] = (axis % 5 == 0) ? 1.0f : 0.0f;
            axis++;
        }

        nova_device = MTLCreateSystemDefaultDevice();
        if (!nova_device) {
            nova_metal_fail(@"no Metal device is available");
            return 0;
        }
        nova_queue = [nova_device newCommandQueue];
        if (!nova_queue) {
            nova_metal_fail(@"could not create a command queue");
            return 0;
        }

        if (!nova_metal_build_pipeline()) {
            return 0;
        }

        /* Two triangles, one quad. The top-left vertex carries UV (0,0) so
         * the PNG is upright instead of mirrored or rotated. */
        NovaMetalVertex vertices[NOVA_METAL_QUAD_VERTICES] = {
            { -0.62f, 0.62f, 0.0f, 0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f },
            { -0.62f, -0.62f, 0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f },
            { 0.62f, -0.62f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f },
            { -0.62f, 0.62f, 0.0f, 0.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f },
            { 0.62f, -0.62f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f },
            { 0.62f, 0.62f, 0.0f, 1.0f, 0.0f, 1.0f, 1.0f, 1.0f, 1.0f },
        };
        nova_vertices = [nova_device newBufferWithBytes:vertices
                                                 length:sizeof(vertices)
                                                options:MTLResourceStorageModeShared];
        if (!nova_vertices) {
            nova_metal_fail(@"could not create the vertex buffer");
            return 0;
        }

        /* Unit cube at the origin, six faces with distinct colours. The -Z
         * magenta face is last on purpose: if depth testing is broken it
         * paints over the front face, which the capture test can detect. */
        NovaMetalVertex cube[NOVA_METAL_CUBE_VERTICES] = {
            /* +X orange */
            { 0.65f, -0.65f, -0.65f, 0.0f, 1.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            { 0.65f, -0.65f, 0.65f, 1.0f, 1.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            { 0.65f, -0.65f, -0.65f, 0.0f, 1.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            { 0.65f, 0.65f, -0.65f, 0.0f, 0.0f, 0.96f, 0.36f, 0.22f, 1.0f },
            /* -X olive */
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            { -0.65f, -0.65f, -0.65f, 1.0f, 1.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            { -0.65f, 0.65f, -0.65f, 1.0f, 0.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            { -0.65f, 0.65f, -0.65f, 1.0f, 0.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            { -0.65f, 0.65f, 0.65f, 0.0f, 0.0f, 0.45f, 0.72f, 0.25f, 1.0f },
            /* +Y green */
            { -0.65f, 0.65f, -0.65f, 0.0f, 1.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            { 0.65f, 0.65f, -0.65f, 1.0f, 1.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            { -0.65f, 0.65f, -0.65f, 0.0f, 1.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            { -0.65f, 0.65f, 0.65f, 0.0f, 0.0f, 0.25f, 0.82f, 0.38f, 1.0f },
            /* -Y teal */
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            { 0.65f, -0.65f, 0.65f, 1.0f, 1.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            { 0.65f, -0.65f, -0.65f, 1.0f, 0.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            { 0.65f, -0.65f, -0.65f, 1.0f, 0.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            { -0.65f, -0.65f, -0.65f, 0.0f, 0.0f, 0.18f, 0.65f, 0.72f, 1.0f },
            /* +Z blue */
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            { 0.65f, -0.65f, 0.65f, 1.0f, 1.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            { -0.65f, -0.65f, 0.65f, 0.0f, 1.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            { 0.65f, 0.65f, 0.65f, 1.0f, 0.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            { -0.65f, 0.65f, 0.65f, 0.0f, 0.0f, 0.24f, 0.42f, 0.95f, 1.0f },
            /* -Z magenta */
            { 0.65f, -0.65f, -0.65f, 0.0f, 1.0f, 0.82f, 0.24f, 0.86f, 1.0f },
            { -0.65f, -0.65f, -0.65f, 1.0f, 1.0f, 0.82f, 0.24f, 0.86f, 1.0f },
            { -0.65f, 0.65f, -0.65f, 1.0f, 0.0f, 0.82f, 0.24f, 0.86f, 1.0f },
            { 0.65f, -0.65f, -0.65f, 0.0f, 1.0f, 0.82f, 0.24f, 0.86f, 1.0f },
            { -0.65f, 0.65f, -0.65f, 1.0f, 0.0f, 0.82f, 0.24f, 0.86f, 1.0f },
            { 0.65f, 0.65f, -0.65f, 0.0f, 0.0f, 0.82f, 0.24f, 0.86f, 1.0f },
        };
        nova_cube_vertices = [nova_device newBufferWithBytes:cube
                                                      length:sizeof(cube)
                                                     options:MTLResourceStorageModeShared];
        if (!nova_cube_vertices) {
            nova_metal_fail(@"could not create the cube vertex buffer");
            return 0;
        }

        /* The lit cube shares the colour cube's positions and UVs, but uses a
         * white tint so the checker stays readable and adds one normal per
         * face. It is a separate buffer, so toggling lighting never changes
         * the ENG-02.004 cube acceptance. */
        NovaMetalVertex lit[NOVA_METAL_LIT_VERTICES];
        int lit_index = 0;
        while (lit_index < NOVA_METAL_LIT_VERTICES) {
            lit[lit_index] = cube[lit_index];
            lit[lit_index].r = 1.0f;
            lit[lit_index].g = 1.0f;
            lit[lit_index].b = 1.0f;
            lit[lit_index].a = 1.0f;
            int face = lit_index / 6;
            if (face == 0) {
                lit[lit_index].nx = 1.0f;
                lit[lit_index].ny = 0.0f;
                lit[lit_index].nz = 0.0f;
            }
            if (face == 1) {
                lit[lit_index].nx = -1.0f;
                lit[lit_index].ny = 0.0f;
                lit[lit_index].nz = 0.0f;
            }
            if (face == 2) {
                lit[lit_index].nx = 0.0f;
                lit[lit_index].ny = 1.0f;
                lit[lit_index].nz = 0.0f;
            }
            if (face == 3) {
                lit[lit_index].nx = 0.0f;
                lit[lit_index].ny = -1.0f;
                lit[lit_index].nz = 0.0f;
            }
            if (face == 4) {
                lit[lit_index].nx = 0.0f;
                lit[lit_index].ny = 0.0f;
                lit[lit_index].nz = 1.0f;
            }
            if (face == 5) {
                lit[lit_index].nx = 0.0f;
                lit[lit_index].ny = 0.0f;
                lit[lit_index].nz = -1.0f;
            }
            lit_index++;
        }
        nova_lit_vertices = [nova_device newBufferWithBytes:lit
                                                     length:sizeof(lit)
                                                    options:MTLResourceStorageModeShared];
        if (!nova_lit_vertices) {
            nova_metal_fail(@"could not create the lit cube vertex buffer");
            return 0;
        }

        /* A white 1x1 fallback keeps the sampler valid before a PNG is loaded,
         * so drawing never depends on texture load order. */
        MTLTextureDescriptor *white_descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:1
                                                              height:1
                                                           mipmapped:NO];
        white_descriptor.usage = MTLTextureUsageShaderRead;
        white_descriptor.storageMode = MTLStorageModeShared;
        nova_texture = [nova_device newTextureWithDescriptor:white_descriptor];
        if (!nova_texture) {
            nova_metal_fail(@"could not create the fallback texture");
            return 0;
        }
        uint32_t white = 0xFFFFFFFFu;
        [nova_texture replaceRegion:MTLRegionMake2D(0, 0, 1, 1)
                        mipmapLevel:0
                          withBytes:&white
                        bytesPerRow:4];

        if (nova_offscreen) {
            nova_running = 0;
            nova_ready = 1;
            return NOVA_METAL_SESSION;
        }

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app finishLaunching];
        nova_metal_build_menu();

        NSString *window_title = title.ptr && title.len > 0
            ? [[NSString alloc] initWithBytes:title.ptr length:(NSUInteger)title.len encoding:NSUTF8StringEncoding]
            : @"Nova Metal Lab";
        NSRect frame = NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height);
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        nova_window = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        if (!nova_window) {
            nova_metal_fail(@"could not create a window");
            return 0;
        }
        nova_window.title = window_title ? window_title : @"Nova Metal Lab";
        [nova_window setRestorable:NO];
        nova_window.backgroundColor = [NSColor colorWithCalibratedRed:0.05 green:0.06 blue:0.08 alpha:1.0];

        nova_view = [[NovaMetalView alloc] initWithFrame:frame device:nova_device];
        nova_view.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
        nova_view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
        nova_view.clearColor = MTLClearColorMake(0.05, 0.06, 0.08, 1.0);
        nova_view.clearDepth = 1.0;
        nova_view.autoResizeDrawable = YES;
        nova_view.paused = YES;
        nova_view.enableSetNeedsDisplay = NO;
        nova_view.framebufferOnly = YES;
        nova_renderer = [[NovaMetalRenderer alloc] init];
        nova_view.delegate = nova_renderer;
        nova_window.contentView = nova_view;
        nova_delegate = [[NovaMetalDelegate alloc] init];
        nova_window.delegate = nova_delegate;
        [app setDelegate:nova_delegate];

        [nova_window center];
        [nova_window makeKeyAndOrderFront:nil];
        [nova_window makeFirstResponder:nova_view];
        [app activateIgnoringOtherApps:YES];
        nova_running = 1;
        nova_ready = 1;
        return NOVA_METAL_SESSION;
    }
}

/* Creates the same device, pipeline, geometry and fallback texture as the lab,
 * but no NSWindow and no MTKView. The GUI host composites the resulting frame
 * into its own bitmap, which keeps one event loop and one save_png path. */
int64_t nova_metal_offscreen(int64_t width, int64_t height) {
    if (width < 64) width = 64;
    if (height < 64) height = 64;
    nova_offscreen = 1;
    int64_t handle = nova_metal_init((nova_str){"", 0}, width, height);
    if (handle == 0) nova_offscreen = 0;
    return handle;
}

/* Drains AppKit events without blocking and reports whether the window is
 * still open. Closing the window stops the Nova loop instead of calling back
 * into it. */
int64_t nova_metal_poll(int64_t handle) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        while (1) {
            NSEvent *event = [app nextEventMatchingMask:NSEventMaskAny
                                              untilDate:[NSDate distantPast]
                                                 inMode:NSDefaultRunLoopMode
                                                dequeue:YES];
            if (!event) break;
            [app sendEvent:event];
        }
    }
    return nova_running ? 1 : 0;
}

/* Polled camera input. The caller reads the five slots, applies them to its
 * camera and then calls reset. Deltas accumulate between polls, so a fast drag
 * is not lost if the render loop is busy. */
int64_t nova_metal_input(int64_t handle, int64_t slot) {
    if (handle != NOVA_METAL_SESSION || !nova_ready) return 0;
    if (slot == 0) return nova_input_orbit_dx;
    if (slot == 1) return nova_input_orbit_dy;
    if (slot == 2) return nova_input_pan_dx;
    if (slot == 3) return nova_input_pan_dy;
    if (slot == 4) return nova_input_scroll;
    return 0;
}

void nova_metal_input_reset(int64_t handle) {
    if (handle != NOVA_METAL_SESSION) return;
    nova_input_orbit_dx = 0;
    nova_input_orbit_dy = 0;
    nova_input_pan_dx = 0;
    nova_input_pan_dy = 0;
    nova_input_scroll = 0;
}

/* Returns 1 when a frame was submitted, 0 when the drawable is not ready yet
 * (window still ordering, or resized to zero). The caller retries. */
int64_t nova_metal_draw(int64_t handle, int64_t red, int64_t green, int64_t blue) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_view) return 0;
    @autoreleasepool {
        nova_view.clearColor = MTLClearColorMake(
            (double)(red < 0 ? 0 : (red > 255 ? 255 : red)) / 255.0,
            (double)(green < 0 ? 0 : (green > 255 ? 255 : green)) / 255.0,
            (double)(blue < 0 ? 0 : (blue > 255 ? 255 : blue)) / 255.0,
            1.0);
        [nova_view draw];
    }
    return 1;
}

/* Resizes the window and its drawable explicitly. MTKView would catch up on
 * the next layout pass, but a capture taken immediately after a resize needs
 * the new size now. Returns 1 when the new size was applied. */
int64_t nova_metal_resize(int64_t handle, int64_t width, int64_t height) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_window || !nova_view) return 0;
    if (width < 64) width = 64;
    if (height < 64) height = 64;
    @autoreleasepool {
        [nova_window setContentSize:NSMakeSize((CGFloat)width, (CGFloat)height)];
        [nova_view setFrame:NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height)];
        CGFloat scale = nova_window.backingScaleFactor > 0 ? nova_window.backingScaleFactor : 1.0;
        nova_view.drawableSize = NSMakeSize((CGFloat)width * scale, (CGFloat)height * scale);
        [nova_window displayIfNeeded];
    }
    return 1;
}

/* Renders the same textured quad into an offscreen texture and writes it as
 * PNG.
 * This is the stable frame a test can diff; it does not depend on the window
 * server compositing the drawable. */
int64_t nova_metal_capture(int64_t handle, nova_str path) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_view) return 0;
    if (!path.ptr || path.len <= 0) {
        nova_metal_fail(@"capture needs a file path");
        return 0;
    }
    @autoreleasepool {
        NSUInteger width = (NSUInteger)(nova_view.drawableSize.width > 0 ? nova_view.drawableSize.width : nova_view.bounds.size.width);
        NSUInteger height = (NSUInteger)(nova_view.drawableSize.height > 0 ? nova_view.drawableSize.height : nova_view.bounds.size.height);
        if (width == 0 || height == 0) {
            nova_metal_fail(@"capture has no drawable size");
            return 0;
        }

        MTLTextureDescriptor *descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:width
                                                              height:height
                                                           mipmapped:NO];
        descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        descriptor.storageMode = MTLStorageModePrivate;
        id<MTLTexture> texture = [nova_device newTextureWithDescriptor:descriptor];
        if (!texture) {
            nova_metal_fail(@"could not create the capture texture");
            return 0;
        }

        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        pass.colorAttachments[0].clearColor =
            MTLClearColorMake((double)nova_sky[0], (double)nova_sky[1], (double)nova_sky[2], 1.0);

        MTLTextureDescriptor *depth_descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                               width:width
                                                              height:height
                                                           mipmapped:NO];
        depth_descriptor.usage = MTLTextureUsageRenderTarget;
        depth_descriptor.storageMode = MTLStorageModePrivate;
        id<MTLTexture> depth = [nova_device newTextureWithDescriptor:depth_descriptor];
        if (!depth) {
            nova_metal_fail(@"could not create the capture depth texture");
            return 0;
        }
        pass.depthAttachment.texture = depth;
        pass.depthAttachment.loadAction = MTLLoadActionClear;
        pass.depthAttachment.storeAction = MTLStoreActionDontCare;
        pass.depthAttachment.clearDepth = 1.0;
        nova_metal_render_pass(pass, 1);

        NSUInteger bytes_per_row = ((width * 4 + 255) / 256) * 256;
        id<MTLBuffer> readback = [nova_device newBufferWithLength:bytes_per_row * height
                                                        options:MTLResourceStorageModeShared];
        if (!readback) {
            nova_metal_fail(@"could not create the capture buffer");
            return 0;
        }
        id<MTLCommandBuffer> buffer = [nova_queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
        [blit copyFromTexture:texture
                  sourceSlice:0
                  sourceLevel:0
                 sourceOrigin:MTLOriginMake(0, 0, 0)
                   sourceSize:MTLSizeMake(width, height, 1)
                     toBuffer:readback
            destinationOffset:0
       destinationBytesPerRow:bytes_per_row
     destinationBytesPerImage:bytes_per_row * height];
        [blit endEncoding];
        [buffer commit];
        [buffer waitUntilCompleted];

        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, readback.contents,
                                                                  bytes_per_row * height, NULL);
        CGImageRef image = CGImageCreate(width, height, 8, 32, bytes_per_row, space,
                                         kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
                                         provider, NULL, false, kCGRenderingIntentDefault);
        if (!image) {
            CGDataProviderRelease(provider);
            CGColorSpaceRelease(space);
            nova_metal_fail(@"could not create the capture image");
            return 0;
        }
        NSString *file_path = [[NSString alloc] initWithBytes:path.ptr
                                                       length:(NSUInteger)path.len
                                                     encoding:NSUTF8StringEncoding];
        NSURL *url = file_path ? [NSURL fileURLWithPath:file_path] : nil;
        CGImageDestinationRef destination = url
            ? CGImageDestinationCreateWithURL((__bridge CFURLRef)url, CFSTR("public.png"), 1, NULL)
            : NULL;
        if (!destination) {
            CGImageRelease(image);
            CGDataProviderRelease(provider);
            CGColorSpaceRelease(space);
            nova_metal_fail(@"could not open the capture path");
            return 0;
        }
        CGImageDestinationAddImage(destination, image, NULL);
        bool ok = CGImageDestinationFinalize(destination);
        CFRelease(destination);
        CGImageRelease(image);
        CGDataProviderRelease(provider);
        CGColorSpaceRelease(space);
        if (!ok) {
            nova_metal_fail(@"could not write the capture PNG");
            return 0;
        }
    }
    return 1;
}

static int nova_metal_ensure_frame_targets(int64_t width, int64_t height) {
    size_t bytes_per_row = (size_t)(((width * 4 + 255) / 256) * 256);
    if (nova_frame_color && nova_frame_depth && nova_frame_readback &&
        nova_frame_width == width && nova_frame_height == height) {
        return 1;
    }
    nova_frame_pixels = NULL;
    nova_frame_color = nil;
    nova_frame_depth = nil;
    nova_frame_readback = nil;
    nova_frame_width = 0;
    nova_frame_height = 0;
    nova_frame_stride = 0;

    MTLTextureDescriptor *colour_descriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                           width:(NSUInteger)width
                                                          height:(NSUInteger)height
                                                       mipmapped:NO];
    colour_descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    colour_descriptor.storageMode = MTLStorageModePrivate;
    nova_frame_color = [nova_device newTextureWithDescriptor:colour_descriptor];
    if (!nova_frame_color) {
        nova_metal_fail(@"could not create the viewport colour texture");
        return 0;
    }

    MTLTextureDescriptor *depth_descriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                           width:(NSUInteger)width
                                                          height:(NSUInteger)height
                                                       mipmapped:NO];
    depth_descriptor.usage = MTLTextureUsageRenderTarget;
    depth_descriptor.storageMode = MTLStorageModePrivate;
    nova_frame_depth = [nova_device newTextureWithDescriptor:depth_descriptor];
    if (!nova_frame_depth) {
        nova_metal_fail(@"could not create the viewport depth texture");
        return 0;
    }

    nova_frame_readback = [nova_device newBufferWithLength:bytes_per_row * (size_t)height
                                                   options:MTLResourceStorageModeShared];
    if (!nova_frame_readback) {
        nova_metal_fail(@"could not create the viewport readback buffer");
        return 0;
    }
    nova_frame_width = width;
    nova_frame_height = height;
    nova_frame_stride = (int64_t)bytes_per_row;
    return 1;
}

/* Renders the current draw list into the shared viewport frame. The GUI host
 * composites it in the same pass as the rest of the shell, so save_png sees the
 * real Metal pixels without a second window or a GPU capture API. */
int64_t nova_metal_render_frame(int64_t handle, int64_t width, int64_t height) {
    if (handle != NOVA_METAL_SESSION || !nova_ready || !nova_device) return 0;
    if (width < 1 || height < 1 || width > 8192 || height > 8192) {
        nova_metal_fail(@"viewport size is unsupported");
        return 0;
    }
    @autoreleasepool {
        if (!nova_metal_ensure_frame_targets(width, height)) return 0;

        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = nova_frame_color;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        pass.colorAttachments[0].clearColor =
            MTLClearColorMake((double)nova_sky[0], (double)nova_sky[1], (double)nova_sky[2], 1.0);
        pass.depthAttachment.texture = nova_frame_depth;
        pass.depthAttachment.loadAction = MTLLoadActionClear;
        pass.depthAttachment.storeAction = MTLStoreActionDontCare;
        pass.depthAttachment.clearDepth = 1.0;
        nova_metal_render_pass(pass, 1);

        id<MTLCommandBuffer> buffer = [nova_queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
        [blit copyFromTexture:nova_frame_color
                  sourceSlice:0
                  sourceLevel:0
                 sourceOrigin:MTLOriginMake(0, 0, 0)
                   sourceSize:MTLSizeMake((NSUInteger)width, (NSUInteger)height, 1)
                     toBuffer:nova_frame_readback
            destinationOffset:0
       destinationBytesPerRow:(NSUInteger)nova_frame_stride
     destinationBytesPerImage:(NSUInteger)(nova_frame_stride * height)];
        [blit endEncoding];
        [buffer commit];
        [buffer waitUntilCompleted];
        nova_frame_pixels = (const uint8_t *)nova_frame_readback.contents;
    }
    return 1;
}

/* Internal C accessor for nova-gui. This never appears in the Nova ABI. */
int64_t nova_metal_frame_view(NovaMetalFrameView *out) {
    if (!out || !nova_frame_pixels || nova_frame_width <= 0 || nova_frame_height <= 0) return 0;
    out->pixels = nova_frame_pixels;
    out->width = nova_frame_width;
    out->height = nova_frame_height;
    out->stride = nova_frame_stride;
    return 1;
}

nova_str nova_metal_env(nova_str name) {
    if (!name.ptr || name.len <= 0) return nova_metal_copy("");
    char key[256];
    int64_t length = name.len < 255 ? name.len : 255;
    memcpy(key, name.ptr, (size_t)length);
    key[length] = '\0';
    const char *value = getenv(key);
    return nova_metal_copy(value ? value : "");
}

nova_str nova_metal_last_error(void) {
    return nova_metal_copy(nova_metal_error);
}

void nova_metal_shutdown(int64_t handle) {
    if (handle != NOVA_METAL_SESSION) return;
    nova_running = 0;
    nova_ready = 0;
    nova_scene_count = 0;
    nova_scene_texture = nil;
    nova_scene_texture_key[0] = '\0';
    nova_mesh_vertices_count = 0;
    nova_mesh_chunks = 0;
    nova_mesh_active = 0;
    nova_mesh_uploaded = 0;
    nova_mesh_buffer = nil;
    nova_mesh_buffer_capacity = 0;
    nova_mesh_texture = nil;
    nova_frame_pixels = NULL;
    nova_frame_width = 0;
    nova_frame_height = 0;
    nova_frame_stride = 0;
    @autoreleasepool {
        nova_frame_readback = nil;
        nova_frame_depth = nil;
        nova_frame_color = nil;
        nova_view.delegate = nil;
        nova_window.delegate = nil;
        /* Closing a programmatically created window can release it outside
         * ARC, which would over-release the strong reference below. */
        nova_window.releasedWhenClosed = NO;
        [nova_window close];
        nova_window = nil;
        nova_renderer = nil;
        nova_view = nil;
        nova_texture = nil;
        nova_lit_vertices = nil;
        nova_cube_vertices = nil;
        nova_vertices = nil;
        nova_depth_state = nil;
        nova_pipeline = nil;
        nova_queue = nil;
        nova_device = nil;
    }
    nova_offscreen = 0;
    nova_metal_error[0] = '\0';
}
