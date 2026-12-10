uniform lowp sampler2D source;
uniform lowp sampler2D mask;
varying highp vec2 qt_TexCoord0;

void main() {
    lowp vec4 m = texture2D(mask, qt_TexCoord0);
    if (m.a < 0.5)
        discard;
    gl_FragColor = texture2D(source, qt_TexCoord0);
}
