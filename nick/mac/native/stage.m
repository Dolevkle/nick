#import "stage.h"
#import <Foundation/Foundation.h>

static const char SHADER[] = {
#embed "shade.metal"
    , 0};

static const NSUInteger FIELD_WIDTH = 2048, FIELD_HEIGHT = 1536, MOST_DROPS = 4096, OUTLINE_SPOTS = 256;
static const int STRIDES[] = {8, 8, 8, 6, 5, 4, 3, 3, 2, 2, 1, 1};

@implementation Stage {
  id<MTLCommandQueue> queue;
  id<MTLRenderPipelineState> dropPass, screenPass, piecePass, shadowPass, bloodPass, outlinePass;
  id<MTLComputePipelineState> settle, relax, slope;
  id<MTLTexture> raw, mass, highA, highB, field, piece, nothing;
  id<MTLBuffer> dropRing[3], outlines;
  NSUInteger outlineCount;
  NSUInteger turn;
  StagePane pool;
  BOOL hasPool;
  uint32_t wetArea[2];
}

- (instancetype)init {
  self = [super init];
  _device = MTLCreateSystemDefaultDevice();
  queue = [_device newCommandQueue];
  NSError *error;
  id<MTLLibrary> library = [_device newLibraryWithSource:@(SHADER) options:nil error:&error];
  if (!library) [NSException raise:@"shader" format:@"%@", error.localizedDescription];
  screenPass = [self pass:library vertex:@"full_vertex" fragment:@"screen_fragment" format:MTLPixelFormatBGRA8Unorm add:NO];
  piecePass = [self pass:library vertex:@"piece_vertex" fragment:@"piece_fragment" format:MTLPixelFormatBGRA8Unorm add:NO];
  shadowPass = [self pass:library vertex:@"piece_vertex" fragment:@"shadow_fragment" format:MTLPixelFormatBGRA8Unorm add:NO];
  bloodPass = [self pass:library vertex:@"full_vertex" fragment:@"blood_fragment" format:MTLPixelFormatBGRA8Unorm add:NO];
  outlinePass = [self pass:library vertex:@"outline_vertex" fragment:@"outline_fragment" format:MTLPixelFormatBGRA8Unorm add:NO];
  dropPass = [self pass:library vertex:@"drop_vertex" fragment:@"drop_fragment" format:MTLPixelFormatR16Float add:YES];
  settle = [self kernel:library name:@"settle"];
  relax = [self kernel:library name:@"relax"];
  slope = [self kernel:library name:@"slope"];
  MTLTextureUsage both = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
  raw = [self texture:MTLPixelFormatR16Float width:FIELD_WIDTH height:FIELD_HEIGHT usage:MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead];
  mass = [self texture:MTLPixelFormatR16Float width:FIELD_WIDTH height:FIELD_HEIGHT usage:both];
  highA = [self texture:MTLPixelFormatR32Float width:FIELD_WIDTH height:FIELD_HEIGHT usage:both];
  highB = [self texture:MTLPixelFormatR32Float width:FIELD_WIDTH height:FIELD_HEIGHT usage:both];
  field = [self texture:MTLPixelFormatRGBA16Float width:FIELD_WIDTH height:FIELD_HEIGHT usage:both];
  nothing = [self texture:MTLPixelFormatRGBA8Unorm width:1 height:1 usage:MTLTextureUsageShaderRead];
  uint32_t clear = 0;
  [nothing replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&clear bytesPerRow:4];
  for (int i = 0; i < 3; i++) dropRing[i] = [_device newBufferWithLength:MOST_DROPS * 12 options:MTLResourceStorageModeShared];
  return self;
}

- (id<MTLTexture>)texture:(MTLPixelFormat)format width:(NSUInteger)width height:(NSUInteger)height usage:(MTLTextureUsage)usage {
  MTLTextureDescriptor *wanted = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:width height:height mipmapped:NO];
  wanted.usage = usage;
  return [_device newTextureWithDescriptor:wanted];
}

- (id<MTLRenderPipelineState>)pass:(id<MTLLibrary>)library vertex:(NSString *)vertex fragment:(NSString *)fragment format:(MTLPixelFormat)format add:(BOOL)add {
  MTLRenderPipelineDescriptor *wanted = [MTLRenderPipelineDescriptor new];
  wanted.vertexFunction = [library newFunctionWithName:vertex];
  wanted.fragmentFunction = [library newFunctionWithName:fragment];
  MTLRenderPipelineColorAttachmentDescriptor *color = wanted.colorAttachments[0];
  color.pixelFormat = format;
  color.blendingEnabled = YES;
  color.sourceRGBBlendFactor = color.sourceAlphaBlendFactor = MTLBlendFactorOne;
  color.destinationRGBBlendFactor = color.destinationAlphaBlendFactor = add ? MTLBlendFactorOne : MTLBlendFactorOneMinusSourceAlpha;
  NSError *error;
  id<MTLRenderPipelineState> state = [_device newRenderPipelineStateWithDescriptor:wanted error:&error];
  if (!state) [NSException raise:@"shader" format:@"%@", error.localizedDescription];
  return state;
}

- (id<MTLComputePipelineState>)kernel:(id<MTLLibrary>)library name:(NSString *)name {
  NSError *error;
  id<MTLComputePipelineState> state = [_device newComputePipelineStateWithFunction:[library newFunctionWithName:name] error:&error];
  if (!state) [NSException raise:@"shader" format:@"%@", error.localizedDescription];
  return state;
}

- (id<MTLCommandBuffer>)commandBuffer {
  return [queue commandBuffer];
}

- (id<MTLTexture>)textureOfPixels:(CVPixelBufferRef)pixels {
  IOSurfaceRef surface = CVPixelBufferGetIOSurface(pixels);
  MTLTextureDescriptor *wanted = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:CVPixelBufferGetWidth(pixels) height:CVPixelBufferGetHeight(pixels) mipmapped:NO];
  return [_device newTextureWithDescriptor:wanted iosurface:surface plane:0];
}

- (void)setPieceWidth:(NSUInteger)width height:(NSUInteger)height rgba:(const uint8_t *)rgba {
  MTLTextureDescriptor *wanted = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:width height:height mipmapped:YES];
  piece = [_device newTextureWithDescriptor:wanted];
  [piece replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:rgba bytesPerRow:width * 4];
  id<MTLCommandBuffer> buffer = [queue commandBuffer];
  id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
  [blit generateMipmapsForTexture:piece];
  [blit endEncoding];
  [buffer commit];
}

- (void)clearPiece {
  piece = nil;
}

- (void)setOutlines:(const float *)spots count:(NSUInteger)count {
  outlineCount = count / OUTLINE_SPOTS;
  outlines = outlineCount > 0 ? [_device newBufferWithBytes:spots length:count * 8 options:MTLResourceStorageModeShared] : nil;
}

- (MTLRenderPassDescriptor *)onto:(id<MTLTexture>)target {
  MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor new];
  pass.colorAttachments[0].texture = target;
  pass.colorAttachments[0].loadAction = MTLLoadActionClear;
  pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
  pass.colorAttachments[0].storeAction = MTLStoreActionStore;
  return pass;
}

- (void)poolDrops:(const float *)drops count:(NSUInteger)count scene:(NickScene)scene into:(id<MTLCommandBuffer>)buffer {
  count = MIN(count, MOST_DROPS);
  hasPool = count > 0;
  if (!hasPool) return;
  turn = (turn + 1) % 3;
  memcpy(dropRing[turn].contents, drops, count * 12);
  float left = INFINITY, top = INFINITY, right = -INFINITY, bottom = -INFINITY;
  for (NSUInteger i = 0; i < count; i++) {
    left = MIN(left, drops[i * 3]);
    right = MAX(right, drops[i * 3]);
    top = MIN(top, drops[i * 3 + 1]);
    bottom = MAX(bottom, drops[i * 3 + 1]);
  }
  float margin = 26;
  left = floorf(left - margin);
  top = floorf(top - margin);
  float wide = ceilf(right + margin) - left, tall = ceilf(bottom + margin) - top;
  float scale = MIN(1.0, MIN((FIELD_WIDTH - 1) / wide, (FIELD_HEIGHT - 1) / tall));
  uint32_t area[2] = {MIN((uint32_t)ceilf(wide * scale), (uint32_t)FIELD_WIDTH), MIN((uint32_t)ceilf(tall * scale), (uint32_t)FIELD_HEIGHT)};
  pool = (StagePane){.field_origin = {left, top}, .field_size = {FIELD_WIDTH / scale, FIELD_HEIGHT / scale}, .field_scale = scale, .pixel_scale = 1};

  id<MTLRenderCommandEncoder> render = [buffer renderCommandEncoderWithDescriptor:[self onto:raw]];
  [render setRenderPipelineState:dropPass];
  [render setVertexBuffer:dropRing[turn] offset:0 atIndex:0];
  [render setVertexBytes:&pool length:sizeof pool atIndex:1];
  [render setVertexBytes:&scene length:sizeof scene atIndex:2];
  [render drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:count];
  [render endEncoding];

  id<MTLComputeCommandEncoder> compute = [buffer computeCommandEncoder];
  MTLSize grid = MTLSizeMake(area[0], area[1], 1), wiped = MTLSizeMake(MAX(area[0], wetArea[0]), MAX(area[1], wetArea[1]), 1), group = MTLSizeMake(16, 16, 1);
  [compute setBytes:area length:sizeof area atIndex:0];
  [compute setComputePipelineState:settle];
  [compute setTexture:raw atIndex:0];
  [compute setTexture:mass atIndex:1];
  [compute dispatchThreads:wiped threadsPerThreadgroup:group];
  [compute setComputePipelineState:relax];
  [compute setTexture:mass atIndex:2];
  const uint32_t nothingSpread[2] = {0, 0};
  id<MTLTexture> from = nothing, to = highA;
  for (size_t i = 0; i < sizeof STRIDES / sizeof *STRIDES * 2; i++) {
    int stride = STRIDES[i / 2];
    [compute setBytes:&stride length:sizeof stride atIndex:1];
    [compute setBytes:i == 0 ? nothingSpread : area length:sizeof area atIndex:0];
    [compute setTexture:from atIndex:0];
    [compute setTexture:to atIndex:1];
    [compute dispatchThreads:grid threadsPerThreadgroup:group];
    from = to;
    to = to == highA ? highB : highA;
  }
  [compute setComputePipelineState:slope];
  [compute setTexture:from atIndex:0];
  [compute setTexture:mass atIndex:1];
  [compute setTexture:field atIndex:2];
  [compute dispatchThreads:wiped threadsPerThreadgroup:group];
  [compute endEncoding];
  memcpy(wetArea, area, sizeof area);
  __weak Stage *weak = self;
  [buffer addCompletedHandler:^(id<MTLCommandBuffer> done) {
    Stage *stage = weak;
    if (stage) stage->_slowestGpuMs = MAX(stage->_slowestGpuMs, (done.GPUEndTime - done.GPUStartTime) * 1000);
  }];
}

- (void)drawScene:(NickScene)scene frame:(id<MTLTexture>)frame origin:(simd_float2)origin size:(simd_float2)size scale:(float)scale to:(id<MTLTexture>)target into:(id<MTLCommandBuffer>)buffer {
  StagePane pane = pool;
  pane.origin = origin;
  pane.size = size;
  pane.pixel_scale = scale;
  if (!hasPool) {
    pane.field_size = simd_make_float2(1, 1);
    pane.field_scale = 1;
  }
  id<MTLRenderCommandEncoder> render = [buffer renderCommandEncoderWithDescriptor:[self onto:target]];
  [render setFragmentBytes:&scene length:sizeof scene atIndex:0];
  [render setFragmentBytes:&pane length:sizeof pane atIndex:1];
  [render setVertexBytes:&scene length:sizeof scene atIndex:0];
  [render setVertexBytes:&pane length:sizeof pane atIndex:1];
  if (scene.frame > 0 && frame) {
    [render setRenderPipelineState:screenPass];
    [render setFragmentTexture:frame atIndex:0];
    [render setFragmentTexture:piece ?: nothing atIndex:1];
    [render drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
  }
  if (outlines && scene.frame > 0) {
    [render setRenderPipelineState:outlinePass];
    [render setVertexBuffer:outlines offset:0 atIndex:0];
    [render drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:OUTLINE_SPOTS * 2 + 2 instanceCount:outlineCount];
    [render setVertexBytes:&scene length:sizeof scene atIndex:0];
  }
  if (piece && scene.hole > 0) {
    simd_float2 low = simd_make_float2(0, 14), none = simd_make_float2(0, 0);
    [render setFragmentTexture:piece atIndex:0];
    [render setRenderPipelineState:shadowPass];
    [render setVertexBytes:&low length:sizeof low atIndex:2];
    [render drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [render setRenderPipelineState:piecePass];
    [render setVertexBytes:&none length:sizeof none atIndex:2];
    [render drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
  }
  if (hasPool) {
    [render setRenderPipelineState:bloodPass];
    [render setFragmentTexture:field atIndex:0];
    [render setFragmentTexture:frame ?: nothing atIndex:1];
    [render drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
  }
  [render endEncoding];
}

- (void)blank:(id<MTLTexture>)target into:(id<MTLCommandBuffer>)buffer {
  [[buffer renderCommandEncoderWithDescriptor:[self onto:target]] endEncoding];
}
@end
