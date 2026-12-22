#version 440
// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// qsb --qt6 -o Aurora.frag.qsb Aurora.frag
layout(location = 0) in vec2 uv;
layout(location = 1) in vec4 folds;
layout(location = 2) in vec4 lights;
layout(location = 3) in vec4 drift;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;
    float aspect;
    float pixel;
    float textEdge;
};

const float tau = 6.28318530718;
const vec3 ink = vec3(7.0,13.0,26.0)/255.0;

float bell(float x)
{
    return exp2(-x*x);
}

vec3 random3(vec2 key)
{
    vec3 q = fract(vec3(key.xyx)*vec3(0.1031,0.11369,0.13787));
    q += dot(q,q.yxz+19.19);
    return fract((q.xxy+q.yzz)*q.zyx);
}

// One small lens per cell. Wrap the seed at the distance travelled during
// one cycle, keeping the specks continuous when the time uniform returns to 0.
vec3 motes(vec2 position, float rows, float travel, float radius, float blur)
{
    vec2 grid = position*rows + vec2(0.44*drift.x + 0.16*drift.w, travel*phase);
    vec2 cell = floor(grid);
    vec3 seed = random3(vec2(cell.x,mod(cell.y,travel))+rows);
    vec2 local = fract(grid)-0.5;
    vec2 p = local + 0.59*(seed.xy-0.5);
    p.x += 0.047*(drift.y*seed.y+drift.z*seed.z);
    float size = max(0.62*pixel*rows, radius*(0.25+seed.z*seed.z));
    float r2 = dot(p,p)/(size*size);
    float lens = exp2(-r2*(1.9-blur)) + 0.18*exp2(-0.15*r2);
    // Let defocused highlights fade out before the next cell.
    lens *= 1.0-smoothstep(0.35,0.5,max(abs(local.x),abs(local.y)));
    float energy = seed.z*seed.z*(0.62+0.38*cos(tau*(seed.x+phase*3.0)));
    vec3 tint = mix(vec3(0.32,0.68,1.0), vec3(0.82,0.96,1.0),seed.y);
    return tint*lens*energy;
}

// A sheaf of fine lines between two moving edges. Fade the lines into a
// translucent surface when the spacing becomes smaller than a pixel.
float silk(float a, float b, float count, float offset)
{
    float width = max(abs(a-b),0.0001);
    float u = (a-b > 0.0 ? a : -a)/width;
    float v = count * u;
    float feather = 1.0 - smoothstep(0.0,1.0,abs(2.0*u-1.0));
    float resolution = smoothstep(1.3,4.0,width/(pixel*count));
    float line = bell((fract(v+0.052*sin(2.1*v+offset))-0.5)*7.0);
    float grain = 0.59 + 0.41*cos(2.47*v+offset);
    return feather * (0.17 + resolution*line*grain);
}

void main()
{
    vec2 p = vec2(uv.x*aspect,uv.y);
    vec4 d = vec4(uv.y)-folds;
    float x = uv.x;
    float t = tau*phase;
    float focus = smoothstep(0.20,0.69,x);
    float light = lights.x * (0.32 + 0.68*focus);
    float seam = bell((folds.y-folds.x)*11.5);
    float core = max(0.0016,pixel*1.1);

    // Low-frequency light behind the ribbons.
    vec2 sky = (uv-lights.zw)*vec2(2.35,2.1);
    vec3 col = vec3(0.008,0.023,0.082);
    col += vec3(0.012,0.095,0.34)*exp2(-dot(sky,sky)*1.8);
    col += vec3(0.007,0.064,0.182)*bell((x-0.94)*4.3)*bell((uv.y-0.53)*2.5);
    col += vec3(0.012,0.13,0.285)*bell(d.x*3.9)*light;
    col += vec3(0.016,0.085,0.17)*bell(d.z*6.2)*lights.y;
    col += vec3(0.065,0.032,0.118)*bell(d.w*5.2)*focus;

    // A wide translucent fold, two crossing edges and a narrow caustic.
    float web = silk(d.x,d.y,14.0,t) + 0.55*silk(d.x,d.z,26.0,1.6-t);
    float line = bell(d.x/core);
    col += vec3(0.17,0.43,0.53)*web*light;
    col += vec3(0.08,0.36,0.48)*bell(d.x*18.0)*light*(0.37 + 0.68*seam);
    col += vec3(0.105,0.295,0.405)*bell(d.x*105.0)*light;
    col += vec3(0.46,0.74,0.76)*line*light;
    col += vec3(0.25,0.55,0.68)*light*(0.28+0.72*lights.y)
         * (0.20*bell(d.y*39.0)+0.69*bell(d.y/core));
    col += vec3(0.18,0.37,0.55)*lights.y
         * (0.28*bell(d.z*34.0)+0.48*bell(d.z/core));
    col += vec3(0.21,0.225,0.45)*light
         * (0.16*bell(d.w*19.0)+0.38*bell(d.w/core));
    col += vec3(0.09,0.36,0.49)*silk(d.w,d.y,23.0,2.0*t)*light;

    float spray = bell(d.x*6.0);
    col += motes(p,26.0,19.0,0.048,0.1)*(0.42+1.6*spray);
    col += motes(p+vec2(0.58,0.11),12.0,11.0,0.049,0.9)*(0.52+0.64*spray);
    col += motes(p,4.8,5.0,0.092,1.3)*0.32;
    col += motes(vec2(p.x-0.10*drift.x,d.x+0.02*drift.y),68.0,39.0,0.060,0.1)*spray*0.85;

    // Protect the text column, including when large fonts push it further right.
    float reveal = smoothstep(textEdge-0.055,textEdge+0.16,x);
    float opacity = mix(0.12+0.08*focus,0.22+0.78*focus,reveal);
    col = min(col,vec3(0.95,1.05,1.7)+1.4*reveal);
    float edge = smoothstep(0.0,0.26,uv.y)*(1.0-smoothstep(0.78,1.0,uv.y));
    // Stationary subpixel grain prevents colour banding in deep blues.
    float noise = fract(52.982 * fract(dot(gl_FragCoord.xy,vec2(0.06711,0.00584))));
    col += (noise-0.5)/230.0;
    col = mix(ink,col,edge*opacity);
    fragColor = vec4(col,1.0)*qt_Opacity;
}
