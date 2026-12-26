#include <flutter/runtime_effect.glsl>

// 移植自 boxproxy/com.box.app & wxxsfxyzm/InstallerX-Revived (Kyant0/AndroidLiquidGlass + MIUIX)
// 严格遵循 Flutter ImageFilter.shader 规范：首个 uniform 为 vec2 size，首个 sampler 为输入纹理。
uniform vec2 u_size;
uniform float u_radius;
uniform float u_refraction_height;
uniform float u_refraction_amount;
uniform float u_depth_effect;
uniform float u_chromatic_aberration;
uniform float u_blur_radius;
uniform float u_vibrancy;
uniform float u_tint_r;
uniform float u_tint_g;
uniform float u_tint_b;
uniform float u_tint_a;
uniform float u_is_dark;
uniform float u_highlight_alpha;
uniform float u_inner_shadow_alpha;

uniform sampler2D u_texture;

out vec4 frag_color;

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  float outside = length(max(cornerCoord, vec2(0.0))) - radius;
  float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
  return outside + inside;
}

vec2 safeNormalize(vec2 v) {
  float len = length(v);
  return len > 0.0001 ? v / len : vec2(0.0, -1.0);
}

vec2 gradSdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  vec2 s = vec2(coord.x >= 0.0 ? 1.0 : -1.0, coord.y >= 0.0 ? 1.0 : -1.0);
  if (cornerCoord.x >= 0.0 || cornerCoord.y >= 0.0) {
    return s * safeNormalize(max(cornerCoord, vec2(0.0)));
  } else {
    float gradX = step(cornerCoord.y, cornerCoord.x);
    return s * vec2(gradX, 1.0 - gradX);
  }
}

float circleMap(float x) {
  float c = clamp(x, 0.0, 1.0);
  return 1.0 - sqrt(max(0.0, 1.0 - c * c));
}

vec4 samplePixel(vec2 px, vec2 safeSize) {
  vec2 uv = clamp(px / safeSize, vec2(0.001), vec2(0.999));
  #ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
  #endif
  return texture(u_texture, uv);
}

vec4 sampleBlur(vec2 px, vec2 safeSize, float radiusPx) {
  if (radiusPx <= 0.5) {
    return samplePixel(px, safeSize);
  }
  vec4 acc = samplePixel(px, safeSize) * 0.24;
  float r1 = radiusPx * 0.65;
  float r2 = radiusPx;
  acc += samplePixel(px + vec2(r1, 0.0), safeSize) * 0.11;
  acc += samplePixel(px - vec2(r1, 0.0), safeSize) * 0.11;
  acc += samplePixel(px + vec2(0.0, r1), safeSize) * 0.11;
  acc += samplePixel(px - vec2(0.0, r1), safeSize) * 0.11;
  acc += samplePixel(px + vec2(r2, r2) * 0.7071, safeSize) * 0.08;
  acc += samplePixel(px + vec2(-r2, r2) * 0.7071, safeSize) * 0.08;
  acc += samplePixel(px + vec2(r2, -r2) * 0.7071, safeSize) * 0.08;
  acc += samplePixel(px + vec2(-r2, -r2) * 0.7071, safeSize) * 0.08;
  return acc;
}

vec3 applyVibrancy(vec3 rgb, float saturation) {
  float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
  return clamp(mix(vec3(luma), rgb, saturation), 0.0, 1.0);
}

void main() {
  vec2 safeSize = max(u_size, vec2(1.0));
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 halfSize = safeSize * 0.5;
  vec2 centeredCoord = fragCoord - halfSize;
  float minHalf = max(min(halfSize.x, halfSize.y), 1.0);
  float radius = clamp(u_radius, 0.0, minHalf);

  float sd = sdRoundedRect(centeredCoord, halfSize, radius);
  float gradRadius = min(radius * 1.5, minHalf);
  vec2 rimGrad = gradSdRoundedRect(centeredCoord, halfSize, gradRadius);

  // 1) 凸透镜折射偏移（仅在边缘 refractionHeight 范围内激活）
  vec2 refractCoord = fragCoord;
  vec2 dispDelta = vec2(0.0);
  if (u_refraction_height > 0.5 && u_refraction_amount > 0.1 && -sd < u_refraction_height) {
    float clampedSd = min(sd, 0.0);
    float d = circleMap(1.0 - (-clampedSd) / u_refraction_height) * (-u_refraction_amount);
    vec2 radial = safeNormalize(centeredCoord);
    vec2 g = safeNormalize(rimGrad + u_depth_effect * radial);
    refractCoord = fragCoord + d * g;

    float denom = max(halfSize.x * halfSize.y, 1.0);
    float dispersionIntensity =
        u_chromatic_aberration * ((centeredCoord.x * centeredCoord.y) / denom);
    dispDelta = d * g * dispersionIntensity;
  }

  // 2) 采样背景：色散（7 波段光谱，严格对齐 Lens.kt）或轻盈清晰模糊
  vec4 baseColor;
  if (u_chromatic_aberration > 0.001 && length(dispDelta) > 0.01) {
    vec4 color = vec4(0.0);
    vec4 red = sampleBlur(refractCoord + dispDelta, safeSize, u_blur_radius);
    color.r += red.r / 3.5;
    color.a += red.a / 7.0;

    vec4 orange = sampleBlur(refractCoord + dispDelta * (2.0 / 3.0), safeSize, u_blur_radius);
    color.r += orange.r / 3.5;
    color.g += orange.g / 7.0;
    color.a += orange.a / 7.0;

    vec4 yellow = sampleBlur(refractCoord + dispDelta * (1.0 / 3.0), safeSize, u_blur_radius);
    color.r += yellow.r / 3.5;
    color.g += yellow.g / 3.5;
    color.a += yellow.a / 7.0;

    vec4 green = sampleBlur(refractCoord, safeSize, u_blur_radius);
    color.g += green.g / 3.5;
    color.a += green.a / 7.0;

    vec4 cyan = sampleBlur(refractCoord - dispDelta * (1.0 / 3.0), safeSize, u_blur_radius);
    color.g += cyan.g / 3.5;
    color.b += cyan.b / 3.0;
    color.a += cyan.a / 7.0;

    vec4 blue = sampleBlur(refractCoord - dispDelta * (2.0 / 3.0), safeSize, u_blur_radius);
    color.b += blue.b / 3.0;
    color.a += blue.a / 7.0;

    vec4 purple = sampleBlur(refractCoord - dispDelta, safeSize, u_blur_radius);
    color.r += purple.r / 7.0;
    color.b += purple.b / 3.0;
    color.a += purple.a / 7.0;

    baseColor = color;
  } else {
    baseColor = sampleBlur(refractCoord, safeSize, u_blur_radius);
  }

  // 3) Vibrancy（饱和度增强 1.5x，匹配 Vibrancy.kt）+ 容器着色
  vec3 vibrant = applyVibrancy(baseColor.rgb, u_vibrancy);
  vec3 tintRgb = vec3(u_tint_r, u_tint_g, u_tint_b);
  vec3 col = mix(vibrant, tintRgb, clamp(u_tint_a, 0.0, 0.85));

  // 4) 液滴按压内阴影（模拟 InnerShadow 顶部凹面暗边）
  if (u_inner_shadow_alpha > 0.001) {
    float innerDist = max(0.0, -sd);
    float shadowBand = (1.0 - smoothstep(0.0, max(12.0, minHalf * 0.45), innerDist));
    float topBias = clamp((halfSize.y - centeredCoord.y) / max(halfSize.y * 2.0, 1.0), 0.15, 1.0);
    col *= (1.0 - u_inner_shadow_alpha * shadowBand * topBias);
  }

  // 5) 双峰 BloomStroke 镜面边缘高光（对齐 iosIndicatorSpecular）
  if (u_highlight_alpha > 0.001) {
    float edgePx = max(0.0, -sd);
    float strokeMask = 1.0 - smoothstep(0.0, 2.2, edgePx);
    float bloomMask = (1.0 - smoothstep(0.0, 6.5, edgePx)) * 0.24;
    vec2 primaryDir = normalize(vec2(-0.55, -0.83));
    vec2 secondaryDir = normalize(vec2(0.55, 0.83));
    float pLobe = pow(max(dot(rimGrad, primaryDir), 0.0), 2.4);
    float sLobe = pow(max(dot(rimGrad, secondaryDir), 0.0), 3.0) * 0.45;
    float baseRim = u_is_dark > 0.5 ? 0.12 : 0.18;
    float highlight = (baseRim + pLobe * 0.85 + sLobe * 0.65) * (strokeMask + bloomMask);
    col += vec3(highlight * u_highlight_alpha);
  }

  frag_color = vec4(clamp(col, 0.0, 1.0), 1.0);
}
