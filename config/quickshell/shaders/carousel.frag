// carousel.frag — panoramic curved-screen warp for the carousel switcher.
// The card is sampled as a segment of the cylinder the panels ring around
// the viewer — you sit INSIDE it: the outer thirds swing toward you
// (magnified) and the frame bows inward at the centre, so a flat screenshot
// reads as a window wrapping around your field of view — the panoramic
// bend of the reference switcher.
//
// Compiled: qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 (must match Qt's
// built-in ShaderEffect vertex profile — wider variant sets fail to link).
// NOTE: quickshell's hot reload serves stale .qsb bytes — recompile, then
// restart qs (kill; qs -n -d) or the old program keeps rendering.
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float curvature;   // 0 = flat screen, ~0.35 = strong wrap
    float focusAmt;    // 1 on the centred card: deepen its bow a touch
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 c = uv - 0.5;

    // horizontal wrap — cubic remap that pins the left/right edges at 0/1
    // (the bezel never clips sideways) while the slope sits above 1 through
    // the middle and below 1 at the outer thirds: the outer thirds of the
    // panel are magnified — its sides swing toward you, the middle recedes,
    // like a window on the ring wrapping around the viewer.
    float k = curvature;
    c.x = (1.0 + k) * c.x - 4.0 * k * c.x * c.x * c.x;

    // vertical bow — the middle columns sample past the top/bottom rows, so
    // the centre of the frame cuts to transparent while the sides keep their
    // full height: the silhouette's top edge dips at the centre and its
    // sides stand taller — the window bends around you, not away from you
    // (the inverse of a curved-monitor bulge).
    float bow = curvature * (0.30 + 0.20 * focusAmt);
    c.y *= 1.0 + bow * (1.0 - 4.0 * c.x * c.x);

    vec2 warped = c + 0.5;
    if (warped.x < 0.0 || warped.x > 1.0 || warped.y < 0.0 || warped.y > 1.0) {
        fragColor = vec4(0.0);
        return;
    }
    fragColor = texture(source, warped) * qt_Opacity;
}
