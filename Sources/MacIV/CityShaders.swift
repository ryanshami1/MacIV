let cityShaderSource = """

#define CITY_HAZE 6.0
#define STREET_GLOW 0.9
struct City {
  float4x4 viewProj; float4x4 shadow[3]; float4 eye; float4 sunDir; float4 sun; float4 amb0; float4 amb1; float4 corona; float4 sky; float4 west; float4 east; float4 edge; float4 cloud; float4 water;
  float4 fog;    // start, end, night, time
  float4 skyA;   // power, exposure, azimuth height, azimuth strength
  float4 skyB;   // sun size, sun power, stars, cloud cover
  float4 grid;   // corner x y, cell size, cells per side
  float4 split;  // shadow distances, texel
  float4 depth;  // near, far, plain, aspect
  float4 right; float4 up; float4 fwd;   // camera axes, w: half extents
};
struct CityLight { float4 at; float4 color; float4 aim; };   // w: range, corona size, cone edge (above 1: all round)
constexpr sampler wrapS(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
constexpr sampler clampS(filter::linear, mip_filter::linear, address::clamp_to_edge);
constexpr sampler shadowS(filter::linear, address::clamp_to_edge, compare_func::less_equal);

static float3 skyBase(float3 d, constant City& c) {
  float3 side = mix(c.east.rgb, c.west.rgb, 0.5 - 0.5 * d.x), haze = float3(0.075, 0.034, 0.011) * CITY_HAZE * c.fog.z * exp(-max(d.z, 0.0) * 5.5);   // the city's own light, hanging in the air
  return haze + side * (1 - saturate(max(d.z, 0.0) * c.skyA.z)) * c.skyA.w + c.sky.rgb;
}
static float3 skyColor(float3 d, constant City& c, texture2d<float> noise, bool full) {
  float3 base = skyBase(d, c); float k = dot(d, c.sunDir.xyz), night = c.fog.z;
  float halo = 0.9375 - 0.0625 * k, s = pow(saturate(k * 12.58 - 11.616), 32.0) - halo * halo * halo + (0.5 * k + 0.5) * c.skyB.x * 0.8;
  float disc = smoothstep(0.99955, 0.9998, k) * c.skyB.y * (full ? 1 : 0), glow = saturate(s * 0.5) * 4 * (1 - night) + disc;
  float3 sun = glow * c.corona.rgb, o = (min(sun * sun * sun * sun, 4.0) + sun + saturate(base * (1 - saturate(glow * max(c.corona.r, max(c.corona.g, c.corona.b)))))) * c.skyA.y;
  if (night > 0) o += smoothstep(0.99985, 0.99993, k) * float3(0.9, 0.95, 1.0) * 3 * night * (full ? 1 : 0);
  if (!full || d.z < 0.005) return o * c.skyA.x;
  float2 p = d.xy / (d.z + 0.16);
  if (c.skyB.z > 0.02) { float2 q = d.xy / (1 + d.z) * 260, id = floor(q), f = fract(q) - 0.5; float h = fract(sin(dot(id, float2(12.9898, 78.233))) * 43758.5453);
    o += step(0.985, h) * smoothstep(0.32, 0.0, length(f)) * fract(h * 571.0) * c.skyB.z * 0.9 * saturate(d.z * 4); }
  float2 u = p * 0.09 + c.fog.w * float2(0.0016, 0.0007);
  float n = noise.sample(wrapS, u, level(0)).r * 0.8 + noise.sample(wrapS, u * 5.3 + 0.37, level(0)).g * 0.2, cover = c.skyB.w;
  float a = saturate((n - (1 - cover)) * 3.2); a = pow(a, 0.757);
  float lit = noise.sample(wrapS, u + c.sunDir.xy * 0.012, level(0)).r, shade = saturate(0.75 + (n - lit) * 2.2);
  float3 cc = (c.cloud.rgb * (0.75 + 0.5 * shade) + c.edge.rgb * 0.28 * shade * (0.4 + 0.6 * saturate(k)) + base * 0.35) * c.skyA.y;
  return mix(o, cc, a * saturate(d.z * 7)) * c.skyA.x;
}
static float3 fogged(float3 o, float3 rel, constant City& c, texture2d<float> noise) {
  float l = length(rel), a = saturate((l - c.fog.x) / (c.fog.y - c.fog.x)); a = 1 - exp(-2.6 * a * a - 0.6 * a);
  float3 d = rel / max(l, 1e-3); d.z = max(d.z, 0.02); return mix(o, skyColor(normalize(d), c, noise, false), a);
}
static float shadowAt(float3 rel, float3 N, constant City& c, depth2d_array<float> sm) {
  float l = length(rel); if (l > c.split.z) return 1;
  int k = l < c.split.x ? 0 : l < c.split.y ? 1 : 2; float3 w = rel + N * (k == 0 ? 0.03 : k == 1 ? 0.1 : 0.35);
  float4 p = c.shadow[k] * float4(w, 1); float2 u = p.xy * float2(0.5, -0.5) + 0.5; if (any(u < 0.002) || any(u > 0.998)) return 1;
  float s = 0; for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) s += sm.sample_compare(shadowS, u + float2(x, y) * c.split.w, k, p.z - 0.0006);
  s /= 9; return mix(s, 1.0, saturate((l - c.split.z * 0.85) / (c.split.z * 0.15)));
}
// Whether a traffic light's lamp is the one showing. North-south and east-west take turns.
static bool showing(float code, float t) { int k = int(code / 1000) - 1; float p = fmod(t + (k >= 3 ? 12.0 : 0.0), 24.0); return k % 3 == (p < 9 ? 2 : p < 11 ? 1 : 0); }
struct Lit { float3 diffuse; float3 spec; };
// Light that streets and walls throw back at each other, between the lamps.
static float3 streetGlow(float3 rel, float3 N, constant City& c, const device float4* glow) {
  float2 g = (rel.xy + c.eye.xy - c.grid.xy) / c.grid.z - 0.5; int n = int(c.grid.w); if (c.fog.z < 0.01) return float3(0);
  float h = max(rel.z + c.eye.z, 0.0), low = c.fog.z * exp(-max(h - 8.0, 0.0) * 0.022) * (0.8 - 0.2 * N.z); float3 usual = float3(1.05, 0.50, 0.15) * low; if (any(g < 0) || any(g >= float(n - 1))) return usual;
  int2 i = int2(g); float2 f = fract(g); float3 a = mix(glow[i.y * n + i.x].rgb, glow[i.y * n + i.x + 1].rgb, f.x), b = mix(glow[(i.y + 1) * n + i.x].rgb, glow[(i.y + 1) * n + i.x + 1].rgb, f.x);
  float2 edge = saturate(min(g, float(n - 1) - g) / 6.0); float3 here = mix(a, b, f.y) * float3(1.25, 0.9, 0.62) * STREET_GLOW; here = here / (1 + max(here.r, max(here.g, here.b)) * 0.4); return mix(usual, here * low + usual * 0.35, edge.x * edge.y);
}
static Lit beams(float3 rel, float3 N, float3 V, float power, constant City& c, const device CityLight* ls, const device ushort* cells) {
  Lit o = { float3(0), float3(0) }; if (c.fog.z < 0.02) return o; float2 g = (rel.xy + c.eye.xy) / 12.0 - (floor(c.eye.xy / 12.0) - 12.0); if (any(g < 0) || any(g >= 24.0)) return o;
  const device ushort* cell = cells + (int(g.y) * 24 + int(g.x)) * 6; float3 R = reflect(-V, N);
  for (int i = 0; i < 6; i++) { ushort id = cell[i]; if (id == 0xFFFF) break; CityLight q = ls[id]; float3 L = q.at.xyz - c.eye.xyz - rel; float d2 = dot(L, L), a = saturate(1 - d2 / (q.at.w * q.at.w)); if (a <= 0) continue; L *= rsqrt(max(d2, 1e-6));
    a *= a * c.fog.z * smoothstep(q.aim.w, 0.97, dot(-L, q.aim.xyz)); float nl = saturate(dot(N, L) * 0.85 + 0.15); o.diffuse += q.color.rgb * a * nl; o.spec += q.color.rgb * a * nl * pow(saturate(dot(L, R)), power); }
  return o;
}
static Lit lamps(float3 rel, float3 N, float3 V, float power, constant City& c, const device CityLight* ls, const device ushort* cells) {
  Lit o = { float3(0), float3(0) }; float2 g = (rel.xy + c.eye.xy - c.grid.xy) / c.grid.z; int n = int(c.grid.w); if (any(g < 0) || any(g >= float(n))) return o;
  const device ushort* cell = cells + (int(g.y) * n + int(g.x)) * 16; float3 R = reflect(-V, N);
  for (int i = 0; i < 16; i++) { ushort id = cell[i]; if (id == 0xFFFF) break;
    CityLight q = ls[id]; float on = q.color.w >= 1000 ? (showing(q.color.w, c.fwd.w) ? 1 : 0) : q.color.w >= 100 ? 1 : c.fog.z; if (on < 0.01) continue; float3 L = q.at.xyz - c.eye.xyz - rel; float d2 = dot(L, L), a = saturate(1 - d2 / (q.at.w * q.at.w)); a *= a; a = a * a - 0.1; if (a <= 0) continue;
    L *= rsqrt(max(d2, 1e-6)); a *= 1.1111 * on; if (q.aim.w < 1) a *= saturate((dot(-L, q.aim.xyz) - q.aim.w) / max(1 - q.aim.w, 0.05) * 1.6);
    float nl = saturate(dot(N, L)); o.diffuse += q.color.rgb * a * nl; o.spec += q.color.rgb * a * nl * pow(saturate(dot(L, R)), power); }
  return o;
}
// The lights a cutscene brings along.
struct SceneLights { int count; float lamp; int b; int d; Light l[24]; };
static Lit sceneLights(float3 rel, float3 N, float3 V, float power, constant City& c, constant SceneLights& s) {
  Lit o = { float3(0), float3(0) }; float3 R = reflect(-V, N);
  for (int i = 0; i < s.count; i++) { Light q = s.l[i]; float3 L = q.posRange.xyz - c.eye.xyz - rel; float d = length(L), a = saturate(1 - d / q.posRange.w); if (a <= 0) continue; L /= max(d, 1e-3);
    a *= a * smoothstep(q.dirCos.w, mix(q.dirCos.w, 1.0, 0.5), dot(-L, q.dirCos.xyz)); float nl = saturate(dot(N, L) * 0.85 + 0.15); o.diffuse += q.color.rgb * a * nl; o.spec += q.color.rgb * a * nl * pow(saturate(dot(L, R)), power); }
  return o;
}
fragment float4 cityFragment(VOut i [[stage_in]], bool front [[front_facing]], constant City& c [[buffer(4)]], constant Draw& d [[buffer(3)]], const device CityLight* ls [[buffer(5)]], const device ushort* cells [[buffer(6)]], const device float4* glow [[buffer(7)]], const device CityLight* bs [[buffer(8)]], const device ushort* bcells [[buffer(9)]], constant SceneLights& own [[buffer(10)]],
    texture2d<float> diff [[texture(0)]], texture2d<float> nm [[texture(1)]], texture2d<float> sm [[texture(2)]], texture2d<float> noise [[texture(3)]], depth2d_array<float> shadows [[texture(4)]]) {
  if (c.depth.w > 0 && i.world.z + c.eye.z < 0.0) discard_fragment();
  float4 t = d.hasDiffuse ? diff.sample(wrapS, i.uv) : float4(0.55, 0.55, 0.55, 1);
  if (d.mode == 1) { if (t.a < 0.35) discard_fragment(); }
  if (d.mode == 2 && d.worldLit) t.a *= i.color.a;
  if (d.mode == 2 && t.a < 0.01) discard_fragment();
  float night = c.fog.z;
  if (d.mode == 4) return float4(min3(i.color.r, i.color.g, i.color.b) > 0.95 ? float3(0) : i.color.rgb, saturate(dot(t, d.spec)) * i.color.a);
  if (d.mode == 3 && !front && !d.worldLit) discard_fragment();
  // The game lights in the colours as stored, without converting them first, so this does too.
  t.rgb *= pow(d.tint.rgb, 1 / 2.2);
  float3 N = dot(i.nrm, i.nrm) > 1e-4 ? normalize(i.nrm) : normalize(cross(dfdx(i.world), dfdy(i.world))), V = normalize(-i.world); if (!front) N = -N;
  if (d.hasNormal) { float3 b = nm.sample(wrapS, i.uv).xyz * 2 - 1; N = bump(N, i.world, i.uv, float3(b.xy, max(b.z, 0.2))); }
  float gloss = d.hasSpec ? dot(sm.sample(wrapS, i.uv).rgb, float3(0.333)) * 0.5 : 0, power = 32, mirror = gloss * 0.06, ao = d.worldLit ? mix(i.color.r, i.color.g, night) : 1;
  if (d.pad == 2) { gloss = 0.7; power = 120; mirror = 0.13; } else if (d.pad == 3) { gloss = 0.8; power = 160; mirror = 0.24; }
  float sh = shadowAt(i.world, N, c, shadows), nl = saturate((dot(N, c.sunDir.xyz) - 0.25) * 1.3333);
  if (d.mode == 1 && d.worldLit) nl = max(nl, 0.35 * saturate(dot(-N, c.sunDir.xyz)) + 0.2);
  float3 light = (c.amb0.rgb + c.amb1.rgb * saturate(0.5 - 0.5 * N.z)) * ao + c.sun.rgb * nl * sh;
  float3 R = reflect(-V, N), spec = c.sun.rgb * sh * nl * pow(saturate(dot(R, c.sunDir.xyz)), power) * gloss;
  Lit l = lamps(i.world, N, V, power, c, ls, cells); light += l.diffuse; spec += l.spec * gloss;
  Lit bl = beams(i.world, N, V, power, c, bs, bcells); light += l.diffuse * (own.lamp - 1); spec += l.spec * gloss * (own.lamp - 1); light += bl.diffuse + streetGlow(i.world, N, c, glow) * ao; spec += bl.spec * gloss;
  Lit sl = sceneLights(i.world, N, V, power, c, own); light += sl.diffuse; spec += sl.spec * gloss;
  if (mirror > 0.001) { float f = 1 - abs(dot(N, V)); f *= f; f = f * f * 0.75 + 0.25; float3 r = R; float up = saturate(r.z * 5 + 0.35); r.z = max(r.z, 0.03);
    spec += skyColor(normalize(r), c, noise, false) * f * up * mirror * 10 * ao * 0.5; }
  float3 o = t.rgb * light + spec;
  if (d.mode == 3) o += t.rgb * i.color.rgb * d.spec.x * (d.pad == 1 ? night : mix(0.35, 1.0, night));
  if (d.tint.w > 1.5) { float rim = 1 - abs(dot(N, V)); o += float3(0.1, 0.45, 1.0) * (rim * rim * 0.7 + 0.08) * (length(c.amb0.rgb) + 0.15); }
  // What a boat has under the water fades into it.
  if (d.boneCount < 0 && c.eye.z > 0) o *= exp(min(i.world.z + c.eye.z, 0.0) * 9);
  float alpha = d.mode == 2 || d.mode == 3 ? t.a : 1; if (d.pad == 3) alpha = saturate(alpha + dot(spec, float3(0.03)));
  o = min(fogged(o, i.world, c, noise), 60.0);
  return float4(o, d.mode == 2 || d.mode == 3 && alpha < 1 ? alpha : 1);
}
// Shadows: depth only, cut-outs keep their holes.
struct SOut { float4 pos [[position]]; float2 uv; };
vertex SOut shadowVertex(uint id [[vertex_id]], uint inst [[instance_id]], const device VIn* v [[buffer(0)]], constant float4x4& vp [[buffer(1)]], const device float4x4* bones [[buffer(2)]], constant Draw& d [[buffer(3)]], constant float4& eye [[buffer(4)]]) {
  VIn x = v[id]; float4x4 m;
  if (d.skinned) { float4 w = float4(x.weights) / 255.0; w /= max(dot(w, float4(1)), 1e-3); int4 b = min(int4(x.bones), int4(abs(d.boneCount) - 1)); m = bones[b.x] * w.x + bones[b.y] * w.y + bones[b.z] * w.z + bones[b.w] * w.w; } else m = bones[inst];
  m[3].xyz -= eye.xyz * m[3].w; SOut o; o.pos = vp * (m * float4(float3(x.pos), 1)); o.pos.z = max(o.pos.z, 0.0); o.uv = float2(x.uv); return o;
}
fragment void shadowCut(SOut i [[stage_in]], texture2d<float> diff [[texture(0)]]) { if (diff.sample(wrapS, i.uv).a < 0.35) discard_fragment(); }

struct Full { float4 pos [[position]]; float2 uv; };
vertex Full fullVertex(uint id [[vertex_id]]) { float2 p = float2((id << 1) & 2, id & 2); Full o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o; }
fragment float4 skyFragment(Full i [[stage_in]], constant City& c [[buffer(4)]], texture2d<float> noise [[texture(3)]]) {
  float2 n = float2(i.uv.x * 2 - 1, 1 - i.uv.y * 2); float3 d = normalize(c.fwd.xyz + c.right.xyz * n.x * c.right.w + c.up.xyz * n.y * c.up.w);
  if (c.depth.w > 0) d.z = -d.z;
  if (d.z < 0) d.z = 0.0; return float4(min(skyColor(normalize(d), c, noise, true), 60.0), 1);
}
struct WOut { float4 pos [[position]]; float3 world; };
vertex WOut waterVertex(uint id [[vertex_id]], const device float4* v [[buffer(0)]], constant City& c [[buffer(4)]]) { WOut o; o.world = v[id].xyz - c.eye.xyz; o.pos = c.viewProj * float4(o.world, 1); return o; }
fragment float4 waterFragment(WOut i [[stage_in]], constant City& c [[buffer(4)]], const device CityLight* ls [[buffer(5)]], const device ushort* cells [[buffer(6)]], texture2d<float> noise [[texture(3)]], depth2d_array<float> shadows [[texture(4)]], texture2d<float> mirror [[texture(5)]]) {
  float2 p = i.world.xy + c.eye.xy; float t = c.fog.w, dist = length(i.world), calm = 1 / (1 + dist * 0.004);
  float2 a = noise.sample(wrapS, p * 0.011 + t * float2(0.004, 0.006)).ba, b = noise.sample(wrapS, p * 0.047 + t * float2(-0.013, 0.009)).ba, e = noise.sample(wrapS, p * 0.17 + t * float2(0.03, -0.02)).ba;
  float3 N = normalize(float3(((a - 0.5) * 0.35 + (b - 0.5) * 0.45 + (e - 0.5) * 0.40) * calm, 1)), V = normalize(-i.world); if (V.z < 0) N = -N;
  float3 R = reflect(-V, N); R.z = max(abs(R.z), 0.02); float f = 1 - saturate(dot(N, V)); f *= f * f * f * f; f = f * 0.6 + 0.2;
  float sh = shadowAt(i.world, float3(0, 0, 1), c, shadows);
  // The mirrored city, shaken by the waves; high pools and fountains only mirror the sky.
  float2 uv = i.pos.xy * float2(c.sunDir.w, c.corona.w) + N.xy * float2(0.10, 0.22) * (0.35 + calm);
  float3 seen = c.depth.z > 0 && abs(i.world.z + c.eye.z) < 1.0 ? mirror.sample(clampS, uv).rgb : skyColor(normalize(R), c, noise, false);
  float3 o = c.water.rgb * c.skyA.x * 0.5 * (0.45 + 0.55 * sh) + seen * f;
  o += c.sun.rgb * sh * pow(saturate(dot(R, c.sunDir.xyz)), 260.0) * 5;
  Lit l = lamps(i.world, N, V, 40, c, ls, cells); o += l.spec * 0.9 + l.diffuse * 0.02;
  return float4(min(fogged(o, i.world, c, noise), 60.0), saturate(0.86 + f * 0.2));
}
struct COut { float4 pos [[position]]; float2 uv; float3 color; };
vertex COut coronaVertex(uint id [[vertex_id]], uint inst [[instance_id]], const device CityLight* ls [[buffer(5)]], constant City& c [[buffer(4)]]) {
  CityLight q = ls[inst]; float3 rel = q.at.xyz - c.eye.xyz; float dist = length(rel), size = (q.color.w >= 1000 ? (showing(q.color.w, c.fwd.w) ? max(fmod(q.color.w, 1000.0), 0.35) : 0) : q.color.w >= 100 || c.fog.z <= 0.01 ? 0 : q.color.w) * (0.5 + min(dist, 500.0) * 0.004); float2 k = float2(id & 1, id >> 1) * 2 - 1; COut o; o.uv = k;
  o.pos = c.viewProj * float4(rel * (1 - min(0.5 / max(dist, 0.6), 0.5)) + (c.right.xyz * k.x + c.up.xyz * k.y) * size, 1); if (dist > c.fog.y || size <= 0) o.pos = float4(0, 0, -1, 1);
  float bright = max(q.color.r, max(q.color.g, q.color.b)); o.color = q.color.rgb / max(bright, 1e-3) * min(bright, 14.0) * (1 - saturate(dist / c.fog.y)) * smoothstep(0.5, 3.0, dist); return o;
}
// Lamps along far streets, and the cars going up and down them. Each stretch of road: two lamps, then four cars.
vertex COut distantVertex(uint id [[vertex_id]], uint inst [[instance_id]], const device float4* s [[buffer(0)]], constant float4& on [[buffer(1)]], constant City& c [[buffer(4)]]) {
  uint n = inst % 6; float4 a = s[inst / 6 * 2], b = s[inst / 6 * 2 + 1]; float3 dir = (b.xyz - a.xyz) / a.w, side = float3(dir.y, -dir.x, 0), p, col; float size, seed = fract(b.w * (1.7 + float(n) * 3.1) + float(n) * 0.37);
  if (n < 2) { p = mix(a.xyz, b.xyz, n == 0 ? 0.0 : 0.5) + side * (n == 0 ? 8.0 : -8.0) + float3(0, 0, 8); col = float3(7.5, 4.3, 1.7); size = 0.9; }
  else { float go = n < 4 ? 1 : -1, k = fract(seed + go * c.fog.w * 13.0 / a.w); p = mix(a.xyz, b.xyz, k) + side * go * 3.5 + float3(0, 0, 0.9); bool coming = dot(dir * go, c.eye.xyz - p) > 0; col = coming ? float3(9, 8.6, 7) : float3(5, 0.35, 0.2); size = seed < 0.3 ? 0 : (coming ? 0.75 : 0.5) * on.x; }
  float3 rel = p - c.eye.xyz; float dist = length(rel), fade = smoothstep(190.0, 270.0, dist) * (1 - saturate(dist / c.fog.y)) * c.fog.z; size *= 0.55 + min(dist, 1800.0) * 0.0026; float2 q = float2(id & 1, id >> 1) * 2 - 1; COut o; o.uv = q; o.color = col * fade;
  o.pos = c.viewProj * float4(rel * 0.985 + (c.right.xyz * q.x + c.up.xyz * q.y) * size, 1); if (fade < 0.004 || size <= 0) o.pos = float4(0, 0, -1, 1); return o;
}
fragment float4 coronaFragment(COut i [[stage_in]]) { float r = saturate(1 - length(i.uv)); return float4(i.color * (r * r * r * 0.9 + smoothstep(0.75, 1.0, r) * 1.2), 1); }

// The picture: exposure follows the scene, then glow, colour and gamma from the game's table.
struct Post { float4 a; float4 near; float4 far; float4 correct; float4 depth; };   // a: exposure, threshold, grey, bloom
fragment float4 copyFragment(Full i [[stage_in]], texture2d<float> t [[texture(0)]]) {
  float2 s = 1.0 / float2(t.get_width(), t.get_height()); float3 o = 0; for (int x = -1; x <= 1; x += 2) for (int y = -1; y <= 1; y += 2) o += t.sample(clampS, i.uv + float2(x, y) * s).rgb; return float4(o * 0.25, 1);
}
fragment float4 adaptFragment(Full i [[stage_in]], texture2d<float> t [[texture(0)]], constant Post& p [[buffer(0)]], constant float4& r [[buffer(1)]]) {
  float l = dot(t.sample(clampS, float2(0.5), level(float(t.get_num_mip_levels() - 1))).rgb, float3(0.2125, 0.7154, 0.0721)) * p.a.x; // Below the game's darkest setting the eye still adjusts a little.
  float a = l < r.x ? r.x * clamp(pow(max(l, 1e-4) / r.x, 0.4), 0.45, 1.0) : min(l, r.y); return float4(a, 0, 0, r.z);
}
fragment float4 blurFragment(Full i [[stage_in]], texture2d<float> t [[texture(0)]], constant float4& s [[buffer(0)]]) {
  float3 o = 0; float w = 0; for (int k = -6; k <= 6; k++) { float g = exp(-float(k * k) / 14.0); o += t.sample(clampS, i.uv + s.xy * float(k), level(s.z)).rgb * g; w += g; } return float4(o / w, 1);
}
fragment float4 finalFragment(Full i [[stage_in]], texture2d<float> hdr [[texture(0)]], texture2d<float> bloom [[texture(1)]], texture2d<float> adapt [[texture(2)]], depth2d<float> depth [[texture(3)]], constant Post& p [[buffer(0)]]) {
  float key = p.a.z / max(adapt.read(uint2(0)).r, 1e-3); float3 o = hdr.sample(clampS, i.uv).rgb * p.a.x, b = max(bloom.sample(clampS, i.uv).rgb * p.a.x - p.a.y / key, 0.0) * p.a.w * 0.25;
  o = (o + b) * key * (1 + 0.3 * p.correct.w);   // the eye doesn't cancel out all of the city's glow
  float z = depth.sample(clampS, i.uv), dist = p.depth.z / (z + p.depth.w), far = saturate((dist - p.depth.x) / (p.depth.y - p.depth.x)); float3 g = mix(p.near.xyz, p.far.xyz, far);
  float l = dot(o, float3(0.2125, 0.7154, 0.0721)); o = max(mix(float3(l), o, g.x), 0.0) * p.correct.rgb * pow(max(saturate(l), 1e-3), g.z - 1);
  // Roll off the brightest parts instead of cutting them.
  float3 h = max(o - 0.8, 0.0); o = min(o, 0.8) + 0.2 * (1 - exp(-h * 5)); return float4(o, 1);
}
"""
