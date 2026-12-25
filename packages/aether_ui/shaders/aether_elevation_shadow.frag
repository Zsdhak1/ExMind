// Adapted from AetherUI rounded_shadow.frag (MIT, assets/fonts/LICENSE-AetherUI).
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform vec2 uOffset;
uniform vec4 uRadii;
uniform vec4 uKey;
uniform vec4 uAmbient;
uniform float uBlur;
uniform float uSpread;
uniform float uAmbientBlur;
uniform float uAmbientY;
uniform float uPad;
out vec4 fragColor;

float erfApprox(float x) {
    float a = abs(x);
    float t = 1.0 + (0.278393 + (0.230389 + 0.078108*a*a)*a)*a;
    t *= t;
    return sign(x) * (1.0 - 1.0/(t*t));
}

float layerAlpha(vec2 p, vec2 h, vec4 radii, float blur) {
    float small = min(h.x,h.y);
    if (small <= 0.0) return 0.0;
    vec2 side = p.x > 0.0 ? radii.xy : radii.zw;
    float r = clamp(p.y > 0.0 ? side.y : side.x, 0.0, small);
    vec2 q = abs(p) - h + vec2(r);
    float d = min(max(q.x,q.y),0.0) + length(max(q,vec2(0.0))) - r;
    float k = 0.70710678118 / max(blur*0.5,0.35);
    float slab = 0.5*(erfApprox((d+2.0*small)*k)-erfApprox(d*k));
    return clamp(slab*erfApprox(max(h.x,h.y)*k),0.0,1.0);
}

void main() {
    vec2 h = uSize*0.5;
    vec2 p = FlutterFragCoord().xy - h;
    float key = uKey.a * layerAlpha(p-uOffset,h+vec2(uSpread),uRadii+vec4(uSpread),uBlur);
    float amb = (1.0-key) * uAmbient.a * layerAlpha(p-vec2(0.0,uAmbientY),h,uRadii,uAmbientBlur);
    vec2 edge = h + vec2(uPad) - abs(p);
    float mask = smoothstep(0.0,clamp(uPad*0.25,1.0,6.0),min(edge.x,edge.y));
    fragColor = vec4(uKey.rgb*key + uAmbient.rgb*amb,key+amb)*mask;
}
