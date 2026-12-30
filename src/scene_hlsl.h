static const char SCENE_HLSL[] = 
R"~~(// The map in 3D. Flat from above it is exactly the painted picture; tilted, the same picture lies on the real ground and the walls stand up.
)~~"
R"~~(cbuffer C : register(b0)
)~~"
R"~~({
)~~"
R"~~(    float4 R;      // screen right (world), how much of the screen a metre is
)~~"
R"~~(    float4 U;      // screen up
)~~"
R"~~(    float4 F;      // into the screen, depth per metre
)~~"
R"~~(    float4 Mid;    // the point in the middle of the view
)~~"
R"~~(    float4 Org;    // corner of the triangles
)~~"
R"~~(    float4 Ext;    // their size
)~~"
R"~~(    float4 Map;    // x0, z1, 1 / width, 1 / height of the picture in metres
)~~"
R"~~(    float4 Hgt;    // lowest floor, highest - lowest, height of the walls, 1 = one of the other floors (pale)
)~~"
R"~~(    float4 Px;     // 1 / width, 1 / height of the target, pixels per metre, how much of the flat picture
)~~"
R"~~(    float4 Tp;     // the view from straight above: middle x, z, 1 / half size, 1 = there is one
)~~"
R"~~(    float4 Look;   // picture detail to use (mip), bicubic 0/1, strength of the lines, picture size x
)~~"
R"~~(    float4 Look2;  // picture size y, -, -, -
)~~"
R"~~(    float4 Mat[96];
)~~"
R"~~(};
)~~"
R"~~(Texture2D Pic : register(t0);
)~~"
R"~~(Texture2D Hmap : register(t1);
)~~"
R"~~(Texture2D Above : register(t2);
)~~"
R"~~(Texture2D Col : register(t3);
)~~"
R"~~(Texture2D Aux : register(t4);
)~~"
R"~~(SamplerState Lin : register(s0);
)~~"
R"~~(SamplerState Pnt : register(s1);
)~~"
R"~~(
)~~"
R"~~(struct V { float4 pos : SV_Position; float3 w : TEXCOORD0; float m : TEXCOORD1; };
)~~"
R"~~(V vsSolid(uint4 v : POSITION)
)~~"
R"~~({
)~~"
R"~~(    V o; float3 p = Org.xyz + float3(v.x, v.y, v.z) / 65535.0 * Ext.xyz; float3 d = p - Mid.xyz;
)~~"
R"~~(    o.pos = float4(dot(d, R.xyz) * R.w, dot(d, U.xyz) * U.w, 0.5 + dot(d, F.xyz) * F.w, 1.0); o.w = p; o.m = (float)v.w; return o;
)~~"
R"~~(}
)~~"
R"~~(V vsAbove(uint4 v : POSITION)
)~~"
R"~~({
)~~"
R"~~(    V o; float3 p = Org.xyz + float3(v.x, v.y, v.z) / 65535.0 * Ext.xyz;
)~~"
R"~~(    o.pos = float4((p.x - Tp.x) * Tp.z, (p.z - Tp.y) * Tp.z, 0.5 - (p.y - Mid.y) * F.w, 1.0); o.w = p; o.m = 0; return o;
)~~"
R"~~(}
)~~"
R"~~(struct Q { float4 pos : SV_Position; float2 uv : TEXCOORD0; };
)~~"
R"~~(Q vsFull(uint i : SV_VertexID)
)~~"
R"~~({
)~~"
R"~~(    Q o; float2 t = float2(i == 1 ? 2.0 : 0.0, i == 2 ? 2.0 : 0.0); o.uv = t; o.pos = float4(t.x * 2.0 - 1.0, 1.0 - t.y * 2.0, 0.0, 1.0); return o;
)~~"
R"~~(}
)~~"
R"~~(
)~~"
R"~~(float2 mapuv(float2 xz) { return float2((xz.x - Map.x) * Map.z, (Map.y - xz.y) * Map.w); }
)~~"
R"~~(// height of the floor, how solid the ground is there, how solid a cut wall is there
)~~"
R"~~(float3 floorAt(float2 uv) { float4 h = Hmap.SampleLevel(Lin, uv, 0); float inside = (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) ? 1.0 : 0.0; float d = 12.0 * (1.0 - h.y); float g = saturate((8.5 - d) / 5.0); float y = Hgt.x + h.x * Hgt.y;
)~~"
R"~~(    inside *= 1.0 - saturate((abs(y - Mid.y) - 90.0) / 40.0) * saturate(Mid.w * 5.0);        // tilted: what lies far above or below the place you look at is left out, it would stand in front of it
)~~"
R"~~(    return float3(y, g * g * (3.0 - 2.0 * g) * inside, saturate((4.0 - d) / 2.4) * inside); }
)~~"
R"~~(// where the look into a cut wall goes through the cut
)~~"
R"~~(float3 cutAt(float3 p, float cut) { float fy = min(F.y, -0.05); float3 q = p + F.xyz * ((cut - p.y) / fy); float3 h = floorAt(mapuv(q.xz)); q = p + F.xyz * ((h.x + Hgt.z - p.y) / fy); return q; }
)~~"
R"~~(
)~~"
R"~~(float4 psAbove(V i) : SV_Target
)~~"
R"~~({
)~~"
R"~~(    float3 h = floorAt(mapuv(i.w.xz)); clip(h.x + Hgt.z - i.w.y); return float4(i.w.y, 0, 0, 1);
)~~"
R"~~(}
)~~"
R"~~(// the back of a cliff, seen from outside: some metres of rock under the edge, like the base of a model
)~~"
R"~~(float base(float3 p, float solid)
)~~"
R"~~({
)~~"
R"~~(    // measured from the height of the floor around here, not from this one spot: between two floors that would jump
)~~"
R"~~(    float2 uv = mapuv(p.xz); float s = 0.0; float2 e = float2(Map.z, Map.w);
)~~"
R"~~(    for (int i = 0; i < 12; i++) { float a = i * 0.5236; float r = (i % 2 == 0) ? 1.6 : 3.0; s += Hmap.SampleLevel(Lin, uv + float2(cos(a), sin(a)) * r * e, 0).x; }
)~~"
R"~~(    float under = Hgt.x + s / 12.0 * Hgt.y + Hgt.z - p.y; return saturate(1.0 - (under - 2.5) / 6.0) * solid;
)~~"
R"~~(}
)~~"
R"~~(float4 psDepth(V i, bool front : SV_IsFrontFace) : SV_Target
)~~"
R"~~({
)~~"
R"~~(    float3 h = floorAt(mapuv(i.w.xz)); float cut = h.x + Hgt.z; float a = h.y; if (!front) a = max(floorAt(mapuv(cutAt(i.w, cut).xz)).z, base(i.w, h.y)); clip(min(cut - i.w.y, min(h.y, a) - 0.02)); return float4(0, 0, 0, 0);
)~~"
R"~~(}
)~~"
R"~~(struct O { float4 col : SV_Target0; float4 aux : SV_Target1; };
)~~"
R"~~(O psSolid(V i, bool front : SV_IsFrontFace)
)~~"
R"~~({
)~~"
R"~~(    float2 uv = mapuv(i.w.xz); float3 h = floorAt(uv); float cut = h.x + Hgt.z;
)~~"
R"~~(    clip(min(cut - i.w.y, h.y - 0.02)); float own = 1.0; float3 q = i.w; if (!front) { q = cutAt(i.w, cut); own = floorAt(mapuv(q.xz)).z; h.y = max(own, base(i.w, h.y)); }
)~~"
R"~~(    clip(h.y - 0.004);
)~~"
R"~~(    float3 n = normalize(cross(ddy(i.w), ddx(i.w))); if (dot(n, F.xyz) > 0.0) n = -n;
)~~"
R"~~(    float3 sun = float3(-0.52, 0.70, 0.49); float lum = saturate(dot(n, sun)); float up = i.w.y - h.x;
)~~"
R"~~(    float3 c; float line_ = 1.0; float a = h.y;
)~~"
R"~~(    float3 rock = lerp(float3(0.41, 0.32, 0.23), float3(0.80, 0.655, 0.47), saturate(lum * 1.1 + 0.12));
)~~"
R"~~(    float3 mat = Mat[(int)(i.m + 0.5)].rgb;
)~~"
R"~~(    if (!front)
)~~"
R"~~(    {
)~~"
R"~~(        // inside of a wall or a rock: you look on the cut. the picture has painted it already, so take it from where the cut is
)~~"
R"~~(        float2 u2 = mapuv(q.xz);
)~~"
R"~~(        c = Pic.SampleLevel(Lin, u2, Look.x).rgb; float wall = saturate((c.g * 1.04 - c.r) * 14.0 + 0.5); float dark = saturate((0.52 - c.r) * 6.0);
)~~"
R"~~(        c = lerp(float3(0.27, 0.225, 0.175), c, max(wall, dark)); c = lerp(rock * lerp(0.72, 0.42, saturate((cut - i.w.y) / 8.0)), c, own); n = normalize(lerp(n, float3(0, 1, 0), own)); up = Hgt.z;
)~~"
R"~~(    }
)~~"
R"~~(    else
)~~"
R"~~(    {
)~~"
R"~~(        float flat_ = saturate((n.y - 0.34) / 0.22);
)~~"
R"~~(        float3 pic = Pic.SampleLevel(Lin, uv, Look.x).rgb;
)~~"
R"~~(        // what lies under something else is not on the picture: the colour of what it is made of, in the shade
)~~"
R"~~(        float2 t = float2((i.w.x - Tp.x) * Tp.z, (i.w.z - Tp.y) * Tp.z) * float2(0.5, -0.5) + 0.5; float topy = Above.SampleLevel(Pnt, t, 0).x; float hid = saturate((topy - i.w.y - 0.35) / 0.5) * Tp.w;
)~~"
R"~~(        float3 plain = mat * (0.42 + 0.42 * lum);
)~~"
R"~~(        float3 ground = lerp(pic, plain, hid);
)~~"
R"~~(        float3 wall = lerp(rock, mat * (0.45 + 0.62 * lum), 0.38);
)~~"
R"~~(        wall *= lerp(0.70, 1.0, saturate(up / 1.5)) ;
)~~"
R"~~(        float course = abs(frac(i.w.y * 1.25) - 0.5) * 2.0; wall *= 1.0 - 0.10 * saturate((course - 0.86) / 0.14) * saturate(Px.z / 14.0);
)~~"
R"~~(        c = lerp(wall, ground, flat_);
)~~"
R"~~(        c = lerp(c, float3(0.60, 0.72, 0.60), 0.55 * saturate(1.0 - (Hgt.z - up) / 0.16) * (1.0 - flat_));
)~~"
R"~~(    }
)~~"
R"~~(    float deep = front ? saturate((-up - 1.6) / 14.0) : 0.0; c = lerp(c, float3(0.455, 0.37, 0.267), 0.85 * deep); a *= 1.0 - 0.75 * deep;
)~~"
R"~~(    if (Hgt.w > 0.5) { float g = dot(c, float3(0.34, 0.40, 0.26)); if (!front) g = 0.30; c = float3(0.68, 0.565, 0.392) * (0.66 + 0.62 * g); a *= 0.50; line_ = 0.45; }
)~~"
R"~~(    O o; o.col = float4(c * a, a); o.aux = float4(dot(i.w - Mid.xyz, F.xyz), n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, a * line_); return o;
)~~"
R"~~(}
)~~"
R"~~(
)~~"
R"~~(float3 cubic(float2 uv)
)~~"
R"~~({
)~~"
R"~~(    float2 size = float2(Look.w, Look2.x); float2 p = uv * size - 0.5; float2 b = floor(p); float2 f = p - b; float2 g = 1.0 - f;
)~~"
R"~~(    float2 w0 = g * g * g / 6.0, w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0, w3 = f * f * f / 6.0, w2 = 1.0 - w0 - w1 - w3;
)~~"
R"~~(    float2 s0 = w0 + w1, s1 = w2 + w3; float2 t0 = (b - 0.5 + w1 / s0) / size, t1 = (b + 1.5 + w3 / s1) / size;
)~~"
R"~~(    return (Pic.SampleLevel(Lin, float2(t0.x, t0.y), 0).rgb * s0.x + Pic.SampleLevel(Lin, float2(t1.x, t0.y), 0).rgb * s1.x) * s0.y + (Pic.SampleLevel(Lin, float2(t0.x, t1.y), 0).rgb * s0.x + Pic.SampleLevel(Lin, float2(t1.x, t1.y), 0).rgb * s1.x) * s1.y;
)~~"
R"~~(}
)~~"
R"~~(// the paper under everything: big soft clouds and a fine grain, fixed to the world so it moves along
)~~"
R"~~(float cloud(float2 p) { float2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f); float2 k = float2(127.1, 311.7); float4 h = frac(sin(float4(dot(i, k), dot(i + float2(1, 0), k), dot(i + float2(0, 1), k), dot(i + float2(1, 1), k))) * 43758.5453); return lerp(lerp(h.x, h.y, f.x), lerp(h.z, h.w, f.x), f.y); }
)~~"
R"~~(float3 paper(float2 s, float k)
)~~"
R"~~({
)~~"
R"~~(    float2 p = Mid.xz + s; float n = cloud(p / 31.0) * 0.55 + cloud(p / 13.0 + 7.3) * 0.30 + cloud(p / 5.0 + 3.1) * 0.15; float2 e = s * Px.z * Px.xy; float dark = dot(e, e);
)~~"
R"~~(    return float3(0.6745, 0.5569, 0.3843) * (1.0 + (0.20 * (n - 0.5) - 0.30 * saturate(dark * 1.6 - 0.05)) * k);
)~~"
R"~~(}
)~~"
R"~~(float3 flatPic(float2 s)          // s = metres from the middle, right and up
)~~"
R"~~({
)~~"
R"~~(    float2 xz = Mid.xz + R.xz * s.x + normalize(float2(U.x, U.z) + float2(0.0, 1e-6)) * s.y; float2 uv = mapuv(xz); float3 c = Look.y > 0.5 ? cubic(uv) : Pic.SampleLevel(Lin, uv, Look.x).rgb;
)~~"
R"~~(    float2 e = min(uv, 1.0 - uv); float in_ = saturate(min(e.x / Map.z, e.y / Map.w) / 8.0); float2 q = s * Px.z * Px.xy; c *= 1.0 - 0.30 * saturate(dot(q, q) * 1.6 - 0.05) * Look2.z; return lerp(paper(s, Look2.z), c, in_);
)~~"
R"~~(}
)~~"
R"~~(float4 psFlat(Q i) : SV_Target
)~~"
R"~~({
)~~"
R"~~(    float2 s = float2(i.uv.x - 0.5, 0.5 - i.uv.y) / Px.xy / Px.z; return float4(flatPic(s), 1);
)~~"
R"~~(}
)~~"
R"~~(float4 psJoin(Q i) : SV_Target
)~~"
R"~~({
)~~"
R"~~(    float w, h; Col.GetDimensions(w, h); float2 e = 1.0 / float2(w, h); float3 sum = float3(0, 0, 0); float3 pap = paper(float2(i.uv.x - 0.5, 0.5 - i.uv.y) / Px.xy / Px.z, Look2.z); float2 mid = i.uv;
)~~"
R"~~(    float k = Look2.y;            // 2 x 2 samples for each pixel (or 1)
)~~"
R"~~(    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++)
)~~"
R"~~(    {
)~~"
R"~~(        float2 u = mid + (float2(x, y) - 0.5) * e * (k > 1.5 ? 1.0 : 0.0);
)~~"
R"~~(        float4 c = Col.SampleLevel(Pnt, u, 0); float4 m = Aux.SampleLevel(Pnt, u, 0);
)~~"
R"~~(        float4 l = Aux.SampleLevel(Pnt, u - float2(e.x, 0), 0), r = Aux.SampleLevel(Pnt, u + float2(e.x, 0), 0), t = Aux.SampleLevel(Pnt, u - float2(0, e.y), 0), b = Aux.SampleLevel(Pnt, u + float2(0, e.y), 0);
)~~"
R"~~(        float bend = max(abs(l.x + r.x - 2.0 * m.x), abs(t.x + b.x - 2.0 * m.x)); float turn = max(length(r.yz - m.yz), length(b.yz - m.yz));
)~~"
R"~~(        float ink = saturate((bend - 0.45) / 0.6) * 0.85; ink = max(ink, saturate((turn - 0.12) / 0.25) * 0.34); ink *= max(m.w, max(max(l.w, r.w), max(t.w, b.w))) * Look.z;
)~~"
R"~~(        float3 q = pap * (1.0 - c.a) + c.rgb; sum += lerp(q, float3(0.11, 0.118, 0.10), ink);
)~~"
R"~~(    }
)~~"
R"~~(    float3 o = sum * 0.25;
)~~"
R"~~(    if (Px.w > 0.001) { float2 s = float2(i.uv.x - 0.5, 0.5 - i.uv.y) / Px.xy / Px.z; o = lerp(o, flatPic(s), Px.w); }
)~~"
R"~~(    return float4(o, 1);
)~~"
R"~~(}
)~~"
;
