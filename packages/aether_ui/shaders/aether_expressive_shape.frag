// Polar basis adapted from AetherUI ExpressiveShapePainter (MIT).
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform vec4 uA; // constant, superellipse, cos4, cos7
uniform vec4 uB; // cos9, cos12, cos8, amplitude
uniform float uRotation;
uniform vec4 uFill;
uniform vec4 uStroke;
uniform vec4 uGlow;
uniform float uWidth;
uniform float uGlowRadius;
uniform float uGlowOpacity;
uniform float uHighlight;
uniform float uAA;
uniform vec4 uOverlay;
out vec4 fragColor;

// Radius and angular derivative. Only evaluate harmonics with nonzero weights.
vec2 harmonic(float c, float n, float t) {
    if (c == 0.0) return vec2(0.0);
    return c * vec2(cos(n*t), -n*sin(n*t));
}

float distancePx(vec2 p, vec2 rad) {
    vec2 q = p/rad;
    float l = length(q);
    if (l < 0.0001) return -0.9*min(rad.x,rad.y);
    float theta = atan(q.y,q.x)-uRotation;
    vec2 r = vec2(uA.x,0.0);
    if (uA.y != 0.0) {
        float x = cos(theta);
        float y = sin(theta);
        float a = pow(abs(x),2.2);
        float b = pow(abs(y),2.2);
        float norm = x*x*a+y*y*b;
        float s = uA.y*pow(norm,-1.0/4.2);
        r += vec2(s, s*x*y*(a-b)/norm);
    }
    r += harmonic(uA.z,4.0,theta) + harmonic(uA.w,7.0,theta);
    r += harmonic(uB.x,9.0,theta) + harmonic(uB.y,12.0,theta) + harmonic(uB.z,8.0,theta);
    float radius = 0.90+(r.x-0.90)*uB.w;
    float slope = radius > 0.15 ? r.y*uB.w : 0.0;
    // The angular derivative is singular at the center. Inside the shape,
    // use the boundary normal so a stroke cannot reappear near the origin.
    vec2 gradient = (q/l - vec2(-q.y,q.x)*(slope/(l*max(l,radius))))/rad;
    return (l-max(0.15,radius))/max(0.0001,length(gradient));
}

vec4 over(vec4 color, float coverage, vec4 dst) {
    float a = color.a*coverage;
    return vec4(color.rgb*a,a)+dst*(1.0-a);
}

float coverage(float distanceValue) {
    return 1.0-smoothstep(-uAA,uAA,distanceValue);
}

void main() {
    vec2 p = FlutterFragCoord().xy - 0.5*uSize;
    vec2 rad = (uSize-vec2(uWidth))*0.5;
    float d = distancePx(p,rad);
    vec4 result = vec4(0.0);
    if (uGlowRadius > 0.5 && uGlowOpacity > 0.005) {
        for (int i=10; i>0; --i) {
            float t = float(i)*0.1;
            result = over(uGlow,coverage(d-uGlowRadius*t)*uGlowOpacity*0.22*exp(-3.0*t*t),result);
        }
    }
    float fill = coverage(d);
    result = over(uFill,fill,result);
    if (uOverlay.a > 0.004) result = over(uOverlay,fill,result);
    float spec = clamp(1.0-(p.y+rad.y*0.96)/max(1.0,rad.y*0.8064),0.0,1.0);
    result = over(vec4(1.0),fill*spec*0.30*uHighlight,result);
    if (uWidth > 0.0) result = over(uStroke,coverage(abs(d)-uWidth*0.5),result);
    fragColor = result;
}
