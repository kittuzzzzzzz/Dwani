#version 320 es

#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform vec4 u_bar_rect;
uniform float u_corner_radius;
uniform float u_refraction;
uniform float u_is_dark;
uniform vec4 u_tint;

uniform sampler2D u_texture_input;

out vec4 frag_color;

float sd_rounded_box(vec2 p, vec2 half_size, float r) {
  vec2 q = abs(p) - (half_size - vec2(r));
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec2 rounded_box_normal(vec2 p, vec2 half_size, float r) {
  vec2 q = abs(p) - (half_size - vec2(r));
  vec2 pos_q = max(q, 0.0);
  if (pos_q.x > 0.0 || pos_q.y > 0.0) {
    return normalize(pos_q + vec2(1e-5)) * sign(p);
  }
  return (q.x > q.y) ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
}

vec3 sample_rgb_chroma(vec2 uv_r, vec2 uv_g, vec2 uv_b) {
  vec2 uv_min = vec2(0.002);
  vec2 uv_max = vec2(0.998);
  return vec3(
    texture(u_texture_input, clamp(uv_r, uv_min, uv_max)).r,
    texture(u_texture_input, clamp(uv_g, uv_min, uv_max)).g,
    texture(u_texture_input, clamp(uv_b, uv_min, uv_max)).b
  );
}

vec3 sample_refracted_blur(vec2 base_uv, vec2 disp_uv, float blur_radius_px, vec2 tex_size) {
  vec2 px_to_uv = 1.0 / max(tex_size, vec2(1.0));
  vec2 uv_r = base_uv - disp_uv * 1.18;
  vec2 uv_g = base_uv - disp_uv;
  vec2 uv_b = base_uv - disp_uv * 0.82;

  vec2 step_uv = blur_radius_px * px_to_uv;
  vec2 diag = step_uv * 0.7071;
  vec2 outer = step_uv * 1.32;

  vec3 accum = sample_rgb_chroma(uv_r, uv_g, uv_b) * 0.24;

  // Inner cross (4 taps * 0.11 = 0.44)
  accum += sample_rgb_chroma(uv_r + vec2(step_uv.x, 0.0), uv_g + vec2(step_uv.x, 0.0), uv_b + vec2(step_uv.x, 0.0)) * 0.11;
  accum += sample_rgb_chroma(uv_r - vec2(step_uv.x, 0.0), uv_g - vec2(step_uv.x, 0.0), uv_b - vec2(step_uv.x, 0.0)) * 0.11;
  accum += sample_rgb_chroma(uv_r + vec2(0.0, step_uv.y), uv_g + vec2(0.0, step_uv.y), uv_b + vec2(0.0, step_uv.y)) * 0.11;
  accum += sample_rgb_chroma(uv_r - vec2(0.0, step_uv.y), uv_g - vec2(0.0, step_uv.y), uv_b - vec2(0.0, step_uv.y)) * 0.11;

  // Diagonals (4 taps * 0.08 = 0.32)
  accum += sample_rgb_chroma(uv_r + diag, uv_g + diag, uv_b + diag) * 0.08;
  accum += sample_rgb_chroma(uv_r + vec2(-diag.x, diag.y), uv_g + vec2(-diag.x, diag.y), uv_b + vec2(-diag.x, diag.y)) * 0.08;
  accum += sample_rgb_chroma(uv_r + vec2(diag.x, -diag.y), uv_g + vec2(diag.x, -diag.y), uv_b + vec2(diag.x, -diag.y)) * 0.08;
  accum += sample_rgb_chroma(uv_r - diag, uv_g - diag, uv_b - diag) * 0.08;

  // Soft outer blend (subtle halo)
  vec3 halo = sample_rgb_chroma(uv_r + outer, uv_g + outer, uv_b + outer) * 0.5 +
              sample_rgb_chroma(uv_r - outer, uv_g - outer, uv_b - outer) * 0.5;
  return mix(accum, halo, 0.14);
}

void main() {
  vec2 safe_size = max(u_size, vec2(1.0));
  vec2 frag_px = FlutterFragCoord().xy;
  vec2 tex_uv = frag_px / safe_size;

#ifdef IMPELLER_TARGET_OPENGLES
  tex_uv.y = 1.0 - tex_uv.y;
#endif

  bool is_cropped =
      abs(safe_size.x - u_bar_rect.z) < 12.0 &&
      abs(safe_size.y - u_bar_rect.w) < 12.0;

  vec2 box_size = is_cropped ? safe_size : max(u_bar_rect.zw, vec2(2.0));
  vec2 local_px = is_cropped ? frag_px : (frag_px - u_bar_rect.xy);

  vec2 half_size = box_size * 0.5;
  float radius = clamp(u_corner_radius, 1.0, min(half_size.x, half_size.y));
  vec2 p = local_px - half_size;

  float dist = sd_rounded_box(p, half_size, radius);
  vec2 normal = rounded_box_normal(p, half_size, radius);

  float bevel_width = min(radius * 0.92, half_size.y * 0.85);
  float edge_t = clamp(-dist / max(bevel_width, 1.0), 0.0, 1.0);

  // Convex glass refraction: strongest optical bend near the rounded rim
  float rim_factor = pow(1.0 - edge_t, 2.15);
  float disp_px = (rim_factor * radius * 0.52 + (1.0 - edge_t) * 3.5) * u_refraction;

  vec2 disp_uv = (normal * disp_px) / safe_size;
#ifdef IMPELLER_TARGET_OPENGLES
  disp_uv.y = -disp_uv.y;
#endif

  float blur_scale = clamp(radius / 33.0, 1.0, 4.0);
  float blur_px = mix(1.8, 5.4, edge_t) * blur_scale;

  vec3 glass_rgb = sample_refracted_blur(tex_uv, disp_uv, blur_px, safe_size);

  // Vivid background bleed-through
  float luma = dot(glass_rgb, vec3(0.299, 0.587, 0.114));
  glass_rgb = mix(vec3(luma), glass_rgb, u_is_dark > 0.5 ? 1.26 : 1.16);

  // Tinted glass layer
  glass_rgb = mix(glass_rgb, u_tint.rgb, u_tint.a);

  // Specular Fresnel highlight along curved bezel
  float rim_band = smoothstep(0.35, 0.0, edge_t);
  float light_angle = clamp(dot(normal, normalize(vec2(-0.42, -0.90))) * 0.5 + 0.5, 0.0, 1.0);
  float fresnel = rim_band * (0.22 + 0.78 * pow(light_angle, 1.6));
  vec3 spec_color = (u_is_dark > 0.5) ? vec3(0.86, 0.94, 1.0) : vec3(1.0);
  glass_rgb += spec_color * fresnel * (u_is_dark > 0.5 ? 0.22 : 0.34);

  // Crisp edge glint
  float inner_line = smoothstep(2.4 * blur_scale, 0.0, abs(dist + 0.8 * blur_scale));
  glass_rgb += spec_color * inner_line * (u_is_dark > 0.5 ? 0.15 : 0.25);

  frag_color = vec4(clamp(glass_rgb, 0.0, 1.0), 1.0);
}
