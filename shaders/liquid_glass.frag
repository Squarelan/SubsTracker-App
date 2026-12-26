#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform float u_radius;
uniform float u_is_dark;
uniform float u_tint_r;
uniform float u_tint_g;
uniform float u_tint_b;
uniform float u_tint_a;
uniform float u_refraction;

uniform sampler2D u_texture;

out vec4 frag_color;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 sampleCoord(vec2 uv) {
  vec2 c = clamp(uv, vec2(0.002), vec2(0.998));
  #ifdef IMPELLER_TARGET_OPENGLES
  c.y = 1.0 - c.y;
  #endif
  return c;
}

vec3 sampleBlurred(vec2 uv, vec2 texel, vec2 disp) {
  vec3 acc = vec3(0.0);

  vec2 o0 = texel * vec2(0.0, 0.0);
  vec2 o1 = texel * vec2(2.0, 0.0);
  vec2 o2 = texel * vec2(-2.0, 0.0);
  vec2 o3 = texel * vec2(0.0, 2.0);
  vec2 o4 = texel * vec2(0.0, -2.0);
  vec2 o5 = texel * vec2(3.2, 3.2);
  vec2 o6 = texel * vec2(-3.2, 3.2);
  vec2 o7 = texel * vec2(3.2, -3.2);
  vec2 o8 = texel * vec2(-3.2, -3.2);

  float wCenter = 0.22;
  float wCross = 0.12;
  float wDiag = 0.075;

  // 色散仅在 R/B 通道微移，保持中心锐度与液体边缘折射质感。
  acc.r += texture(u_texture, sampleCoord(uv + o0 + disp)).r * wCenter;
  acc.g += texture(u_texture, sampleCoord(uv + o0)).g * wCenter;
  acc.b += texture(u_texture, sampleCoord(uv + o0 - disp)).b * wCenter;

  acc += texture(u_texture, sampleCoord(uv + o1)).rgb * wCross;
  acc += texture(u_texture, sampleCoord(uv + o2)).rgb * wCross;
  acc += texture(u_texture, sampleCoord(uv + o3)).rgb * wCross;
  acc += texture(u_texture, sampleCoord(uv + o4)).rgb * wCross;

  acc.r += texture(u_texture, sampleCoord(uv + o5 + disp * 0.5)).r * wDiag;
  acc.g += texture(u_texture, sampleCoord(uv + o5)).g * wDiag;
  acc.b += texture(u_texture, sampleCoord(uv + o5 - disp * 0.5)).b * wDiag;

  acc += texture(u_texture, sampleCoord(uv + o6)).rgb * wDiag;
  acc += texture(u_texture, sampleCoord(uv + o7)).rgb * wDiag;
  acc += texture(u_texture, sampleCoord(uv + o8)).rgb * wDiag;

  return acc;
}

void main() {
  vec2 safeSize = max(u_size, vec2(1.0));
  vec2 uv = FlutterFragCoord().xy / safeSize;

  float minSide = min(safeSize.x, safeSize.y);
  vec2 halfExt = safeSize / minSide * 0.5;
  vec2 p = (uv - vec2(0.5)) * (safeSize / minSide);
  float r = clamp(u_radius, 0.0, 0.5);

  float sd = sdRoundedBox(p, halfExt, r);
  float eps = 0.004;
  float gx = sdRoundedBox(p + vec2(eps, 0.0), halfExt, r) -
             sdRoundedBox(p - vec2(eps, 0.0), halfExt, r);
  float gy = sdRoundedBox(p + vec2(0.0, eps), halfExt, r) -
             sdRoundedBox(p - vec2(0.0, eps), halfExt, r);
  vec2 rawGrad = vec2(gx, gy);
  float gradLen = length(rawGrad);
  vec2 normal = gradLen > 0.0001 ? rawGrad / gradLen : vec2(0.0, -1.0);

  // 靠边凸透镜折射权重
  float rim = smoothstep(-0.34, 0.0, sd);
  float refractStrength = rim * rim * u_refraction;
  vec2 refractOffset = -normal * refractStrength;
  vec2 texel = vec2(1.0) / safeSize;
  vec2 dispersion = normal * rim * 0.0024;

  vec3 backdrop = sampleBlurred(uv + refractOffset, texel, dispersion);

  // 叠加主题玻璃着色
  vec3 tintColor = vec3(u_tint_r, u_tint_g, u_tint_b);
  vec3 col = mix(backdrop, tintColor, clamp(u_tint_a, 0.0, 0.85));

  // 顶部柔和光泽与定向边缘高光
  float topSheen = (1.0 - uv.y) * (u_is_dark > 0.5 ? 0.08 : 0.16);
  vec2 keyLight = normalize(vec2(-0.55, -0.83));
  vec2 bounceLight = normalize(vec2(0.55, 0.83));
  float keySpec = pow(max(dot(normal, keyLight), 0.0), 3.0) * smoothstep(-0.10, 0.0, sd);
  float bounceSpec = pow(max(dot(normal, bounceLight), 0.0), 4.0) * smoothstep(-0.10, 0.0, sd);
  float specGain = u_is_dark > 0.5 ? 0.24 : 0.36;

  col += vec3(topSheen * 0.5 + keySpec * specGain + bounceSpec * specGain * 0.45);

  frag_color = vec4(clamp(col, 0.0, 1.0), 1.0);
}
