#include <metal_stdlib>
using namespace metal;

constant uint OUTLINE_SPOTS = 256;

struct Scene {
  float frame, veil, hole, grain;
  float home_x, home_y, home_w, home_h;
  float pull_x, pull_y, grab_x, grab_y;
  float scale, lift, fade, wobble;
  float pulse, time;
  float pointer_x, pointer_y;
};
struct Pane { float2 origin, size; float2 field_origin, field_size; float field_scale; float pixel_scale; };
struct Full { float4 at [[position]]; float2 uv; };

vertex Full full_vertex(uint i [[vertex_id]]) {
  float2 uv = float2((i << 1) & 2, i & 2);
  return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv };
}

struct Speck { float4 at [[position]]; float size [[point_size]]; float amount; };

vertex Speck drop_vertex(uint i [[vertex_id]], const device packed_float3 *drops [[buffer(0)]], constant Pane &pane [[buffer(1)]], constant Scene &scene [[buffer(2)]]) {
  float3 drop = drops[i];
  float reach = 11.5 * scene.grain * 1.24 * mix(0.55, 1.0, drop.z);
  float2 uv = (drop.xy - pane.field_origin) / pane.field_size;
  return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), max(2.0, reach * 2 * pane.field_scale), saturate(drop.z * 1.4) };
}
fragment float drop_fragment(Speck in [[stage_in]], float2 at [[point_coord]]) {
  float2 d = at * 2 - 1;
  float near = max(0.0, 1 - dot(d, d));
  return near * near * near * in.amount;
}

kernel void settle(texture2d<float, access::read> raw [[texture(0)]], texture2d<float, access::write> mass [[texture(1)]], uint2 at [[thread_position_in_grid]]) {
  mass.write(saturate((raw.read(at).r - 0.5) * 0.25), at);
}
kernel void relax(texture2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]], texture2d<float, access::read> mass [[texture(2)]], constant uint2 &area [[buffer(0)]], constant int &stride [[buffer(1)]], uint2 at [[thread_position_in_grid]]) {
  float m = mass.read(at).r;
  if (m <= 0) { to.write(0, at); return; }
  int2 p = int2(at), top = int2(area) - 1;
  auto h = [&](int2 d) { int2 q = p + d * stride; return any(q < 0) || any(q > top) ? 0.0 : from.read(uint2(q)).r; };
  float around = h(int2(1, 0)) + h(int2(-1, 0)) + h(int2(0, 1)) + h(int2(0, -1));
  to.write((around * 0.25 + float(stride * stride)) * m, at);
}
kernel void slope(texture2d<float, access::read> height [[texture(0)]], texture2d<float, access::read> mass [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant uint2 &area [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
  int2 p = int2(at), top = int2(area) - 1;
  auto h = [&](int2 d) { return height.read(uint2(clamp(p + d, int2(0), top))).r; };
  float3 n = float3(h(int2(-1, 0)) - h(int2(1, 0)), h(int2(0, -1)) - h(int2(0, 1)), 4 * sqrt(h(int2(0))));
  out.write(float4(n / sqrt(dot(n, n) + 0.0001), mass.read(at).r), at);
}

static float shine(float3 r, float3 center, float3 spread) {
  float3 d = (r - center) / spread;
  return exp(-dot(d, d));
}

struct Lit { float3 color; float strength; float gloss; };

static Lit light(float3 n) {
  float3 r = 2 * n * n.z - float3(0, 0, 1);
  float sun = max(0.0, dot(n, float3(-0.56, -0.77, 0.30)));
  float rim = pow(1 - n.z, 2.0);
  float ruby = 0.43 + 0.48 * sun * sun + 0.45 * pow(max(0.0, dot(n.xy, float2(0.36, 0.91))), 3.0) + 0.31 * rim;
  float gloss = 1.28 * shine(r, float3(-0.41, -0.78, 0.47), float3(0.38, 0.109, 0.6))
              + 0.42 * shine(r, float3(-0.46, -0.76, 0.54), float3(0.68, 0.29, 0.82))
              + 0.30 * shine(r, float3(-0.88, -0.18, -0.17), float3(0.095, 0.31, 0.70))
              + 0.34 * shine(r, float3(0.62, 0.63, -0.44), float3(0.31, 0.11, 0.65))
              + rim * sun * 0.5;
  return { float3(0.97, 0.037, 0.114) * (0.65 + 0.35 * ruby), ruby, gloss };
}

static float grit(float2 p) {
  float3 q = fract(p.xyx * float3(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

struct Wet { float4 color; float shadow; float2 bend; };

static Wet blood(float2 at, constant Pane &pane, constant Scene &scene, texture2d<float> field) {
  constexpr sampler soft(filter::linear, address::clamp_to_zero);
  float2 uv = (at - pane.field_origin) / pane.field_size;
  float2 texel = 1 / (pane.field_size * pane.field_scale);
  float4 s = 0;
  for (int i = 0; i < 4; i++) s += field.sample(soft, uv + (float2(i & 1, i >> 1) - 0.5) * 0.7 * texel) * 0.25;
  float shadow = 0;
  for (int i = 0; i < 4; i++) shadow += field.sample(soft, uv + (float2(-1.5, -4) + (float2(i & 1, i >> 1) - 0.5) * 5) * pane.field_scale * texel).a * 0.25;
  float wet = smoothstep(0.02, 0.16, s.a);
  if (wet <= 0) return { float4(0), smoothstep(0.02, 0.4, shadow), float2(0) };
  float3 n = normalize(s.rgb + float3(0, 0, 0.0001));
  Lit lit = light(n);
  float thick = smoothstep(0.08, 0.8, s.a);
  float body = mix(0.82, 0.17 + 0.72 * lit.strength * lit.strength, thick);
  float grain = 1 + 0.10 * (grit(floor(at * pane.pixel_scale)) - 0.5) * thick;
  float3 color = lit.color * body * grain + float3(0.10, 0.0, 0.012) * scene.pulse;
  float gloss = smoothstep(0.07, 1.0, lit.gloss);
  color = mix(color, float3(1.0, 0.955, 0.93), gloss * mix(0.45, 0.97, smoothstep(0.25, 0.9, s.a)));
  return { float4(color, wet), smoothstep(0.02, 0.4, shadow), n.xy * (1 - n.z) * wet };
}

fragment float4 screen_fragment(Full in [[stage_in]], constant Scene &scene [[buffer(0)]], constant Pane &pane [[buffer(1)]], texture2d<float> frame [[texture(0)]], texture2d<float> piece [[texture(1)]]) {
  constexpr sampler exact(filter::nearest, address::clamp_to_edge);
  constexpr sampler soft(filter::linear, address::clamp_to_zero);
  float2 at = pane.origin + in.uv * pane.size;
  float3 color = frame.sample(exact, in.uv).rgb;
  float2 edge = min(in.uv, 1 - in.uv) * pane.size;
  float rim = saturate(exp(-edge.x / 34.0) + exp(-edge.y / 34.0));
  color = mix(color, float3(0.30, 0.0, 0.025), rim * 0.34 * scene.veil);
  if (scene.hole > 0) {
    float2 q = (at - float2(scene.home_x, scene.home_y)) / float2(scene.home_w, scene.home_h);
    float gone = piece.sample(soft, q).a;
    float below = piece.sample(soft, q - float2(0, 5) / float2(scene.home_w, scene.home_h)).a;
    float3 wound = mix(float3(0.10, 0.0, 0.012), float3(0.30, 0.0, 0.03), saturate(1 - below));
    color = mix(color, wound, gone * scene.hole);
  }
  return float4(color, 1) * scene.frame;
}

struct Sheet { float4 at [[position]]; float2 uv; };

vertex Sheet piece_vertex(uint i [[vertex_id]], constant Scene &scene [[buffer(0)]], constant Pane &pane [[buffer(1)]], constant float2 &shift [[buffer(2)]]) {
  float2 room = 40 / float2(scene.home_w, scene.home_h);
  float2 uv = float2(i & 1, i >> 1) * (1 + 2 * room) - room;
  float2 grab = float2(scene.grab_x, scene.grab_y);
  float2 from = (uv * float2(scene.home_w, scene.home_h) - grab) * scene.scale;
  float c = cos(scene.wobble), s = sin(scene.wobble);
  float2 at = float2(scene.home_x, scene.home_y) + grab + float2(from.x * c - from.y * s, from.x * s + from.y * c) + float2(scene.pull_x, scene.pull_y) + shift * scene.lift;
  float2 p = (at - pane.origin) / pane.size;
  return { float4(p * float2(2, -2) + float2(-1, 1), 0, 1), uv };
}
fragment float4 piece_fragment(Sheet in [[stage_in]], constant Scene &scene [[buffer(0)]], texture2d<float> piece [[texture(0)]]) {
  constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_zero);
  float4 c = piece.sample(soft, in.uv);
  return float4(c.rgb * c.a, c.a) * scene.fade;
}
fragment float4 shadow_fragment(Sheet in [[stage_in]], constant Scene &scene [[buffer(0)]], texture2d<float> piece [[texture(0)]]) {
  constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_zero);
  float a = 0;
  for (int i = 0; i < 9; i++) a += piece.sample(soft, in.uv + float2(i % 3 - 1, i / 3 - 1) * 7 / float2(scene.home_w, scene.home_h), level(4)).a / 9;
  return float4(0, 0, 0, a * 0.42 * scene.lift * scene.fade);
}

fragment float4 blood_fragment(Full in [[stage_in]], constant Scene &scene [[buffer(0)]], constant Pane &pane [[buffer(1)]], texture2d<float> field [[texture(0)]], texture2d<float> frame [[texture(1)]]) {
  float2 at = pane.origin + in.uv * pane.size;
  Wet wet = blood(at, pane, scene, field);
  float shade = wet.shadow * 0.34 * (1 - wet.color.a);
  float3 color = wet.color.rgb * wet.color.a;
  float cover = wet.color.a;
  return float4(color, cover + shade * (1 - cover));
}

struct Line { float4 at [[position]]; };

vertex Line outline_vertex(uint i [[vertex_id]], uint which [[instance_id]], const device packed_float2 *spots [[buffer(0)]], constant Pane &pane [[buffer(1)]]) {
  uint spot = i / 2 % OUTLINE_SPOTS, first = which * OUTLINE_SPOTS;
  float2 at = spots[first + spot], before = spots[first + (spot + OUTLINE_SPOTS - 1) % OUTLINE_SPOTS], after = spots[first + (spot + 1) % OUTLINE_SPOTS];
  float2 along = normalize(after - before + 0.0001);
  float2 p = (at + float2(-along.y, along.x) * (i % 2 ? 0.75 : -0.75) - pane.origin) / pane.size;
  return { float4(p * float2(2, -2) + float2(-1, 1), 0, 1) };
}
fragment float4 outline_fragment(Line in [[stage_in]], constant Scene &scene [[buffer(0)]]) {
  return float4(0.82, 0.10, 0.16, 1) * 0.5 * scene.veil * scene.frame;
}
