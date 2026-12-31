#pragma once
#import "nick.h"
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <simd/simd.h>

typedef struct {
  simd_float2 origin, size, field_origin, field_size;
  float field_scale, pixel_scale;
} StagePane;

@interface Stage : NSObject
@property(readonly) id<MTLDevice> device;
@property(readonly) double slowestGpuMs;
- (id<MTLTexture>)textureOfPixels:(CVPixelBufferRef)pixels;
- (void)setPieceWidth:(NSUInteger)width height:(NSUInteger)height rgba:(const uint8_t *)rgba;
- (void)clearPiece;
- (void)setOutlines:(const float *)spots count:(NSUInteger)count;
- (void)poolDrops:(const float *)drops count:(NSUInteger)count scene:(NickScene)scene into:(id<MTLCommandBuffer>)buffer;
- (void)drawScene:(NickScene)scene frame:(id<MTLTexture>)frame origin:(simd_float2)origin size:(simd_float2)size scale:(float)scale to:(id<MTLTexture>)target into:(id<MTLCommandBuffer>)buffer;
- (void)blank:(id<MTLTexture>)target into:(id<MTLCommandBuffer>)buffer;
- (id<MTLCommandBuffer>)commandBuffer;
@end
