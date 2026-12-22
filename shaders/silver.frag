#version 460 core
#include <flutter/runtime_effect.glsl>
uniform vec2 uCenter;
uniform float uRadius;
uniform vec3 uRight;
uniform vec3 uDown;
uniform vec3 uEye;
uniform float uPixel;    // one device pixel, in coin radii
uniform float uSamples;
uniform float uGold;     // 0 = silver, 1 = gold
uniform float uBright;   // 1 = only the light that blooms
uniform sampler2D uStrike;
uniform sampler2D uNormal;
uniform sampler2D uSilver;
out vec4 fragColor;

// All distances are in coin radii. The engraving and the mesh share
// the same strike. uStrike: R = depth, G = lettering, B = accessibility.
// uNormal: RG = surface normal, B = polished field.
const float base = 27.0 / 605.0;
const float rise = 21.0 / 605.0;
const float texel = 1.0 / 1280.0;
const float dieScale = .374;
const vec3 center = vec3(0., -.089, 0.);
const float apothem = .794654;
// Face normals of a regular D20, turned so that square on it is the logo.
const vec3 f0=vec3(0.739957,0.533764,0.409340);
const vec3 f1=vec3(0.658007,-0.089195,0.747710);
const vec3 f2=vec3(0.742947,-0.612491,0.269972);
const vec3 f3=vec3(0.125880,-0.967430,0.219622);
const vec3 f4=vec3(-0.340427,-0.663498,0.666243);
const vec3 f5=vec3(-0.011555,-0.120719,0.992619);
const vec3 f6=vec3(-0.343418,0.482757,0.805611);
const vec3 f7=vec3(0.121042,0.887250,0.445125);
const vec3 f8=vec3(-0.875544,-0.395478,0.277523);
const vec3 f9=vec3(-0.877392,0.312947,0.363658);

float sat(float x) { return clamp(x, 0., 1.); }
float square(float x) { return x*x; }
float grain(vec2 x) {
  vec3 q = fract(vec3(x.xyx)*vec3(.1031,.1030,.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x+q.y)*q.z);
}
vec3 view(vec3 v) {
  return vec3(dot(uRight,v), dot(uDown,v), dot(uEye,v));
}
// Reflected light to metal. Both strikes share one light set, and differ only in
// how the metal colours it: gold turns to amber in the shade, silver stays cool.
vec3 metalTone(float t) {
  t=max(t,0.);
  t=t<.86 ? t : .86+.40*(1.-exp(-(t-.86)/.40));
  float d=sat(t/.55), h=sat((t-.55)/.45), w=smoothstep(.96,1.24,t);
  vec3 ag=mix(mix(vec3(.034,.036,.044),vec3(.625,.632,.648),d),vec3(.972,.970,.960),h);
  vec3 au=mix(mix(vec3(.085,.032,.006),vec3(.745,.455,.110),d),vec3(1.,.835,.420),h);
  ag=mix(ag,vec3(1.),w);
  au=mix(au,vec3(1.,.965,.800),w);
  return mix(ag,au,uGold);
}
float box(float x, float at, float w, float soft) {
  return smoothstep(-soft,soft,w-abs(x-at));
}
// The studio seen by polished metal. Bright panels with firm edges in a dark
// room: that contrast is what reads as precious metal rather than as tin. The
// panels stand at an angle, so they sweep across the coin as it turns.
float studio(vec2 r, float blur) {
  float t=r.x*.77+r.y*.64;
  float u=r.y*.77-r.x*.64;
  float s=.035+blur;
  return .17+.05*sin(u*2.6+.6)
    +(.80-.62*(t+.36)-.10*u)*box(t,-.36,.21,s)
    +.62*box(t,.40,.055,s*.8)
    +.34*box(t,.60,.045,s*.8)
    +.80*box(t,-1.04,.16,s)
    +.55*box(t,1.12,.14,s);
}
// Blasted silver: a wide key, a cool fill and a soft sheen.
float frosted(vec3 n) {
  float key=max(0.,dot(n,vec3(0.,-.70,.714)));
  float fill=max(0.,dot(n,vec3(.42,.52,.742)));
  float sheen=pow(max(0.,dot(n,vec3(0.,-.375,.927))),14.);
  return .30+.44*key+.16*fill+.22*sheen;
}

void slab(vec3 n, vec3 p, vec3 d, inout float lo, inout float hi, inout vec3 face) {
  float div = dot(n,d);
  float proj = dot(n,p);
  float side = div < 0. ? -1. : 1.;
  float slope = max(abs(div),.00001);
  float t = (apothem - side*proj)/slope;
  lo = max(lo,(-apothem-side*proj)/slope);
  if (t < hi) { hi=t; face=n*side; }
}

// The ten antipodal face pairs of the D20. Clip the view ray
// analytically against the twenty planes, with no dependence on mesh order.
void bevel(vec3 n, vec3 point, vec3 face, inout float gap, inout vec3 adj) {
  float f = dot(n,point);
  float g = apothem-abs(f);
  if (abs(dot(n,face)) < .99 && g < gap) {gap=g; adj=n*sign(f);}
}
float meet(vec3 p, out vec3 face) {
  vec3 q = (p-center)/dieScale;
  vec3 ray = uEye/dieScale;
  float front=20., back=-20.;
  face=vec3(0.);
  slab(f0,q,ray,back,front,face);
  slab(f1,q,ray,back,front,face);
  slab(f2,q,ray,back,front,face);
  slab(f3,q,ray,back,front,face);
  slab(f4,q,ray,back,front,face);
  slab(f5,q,ray,back,front,face);
  slab(f6,q,ray,back,front,face);
  slab(f7,q,ray,back,front,face);
  slab(f8,q,ray,back,front,face);
  slab(f9,q,ray,back,front,face);
  return front < back ? -20. : front;
}
// [world] is a point on [face] of the die. [bezel] darkens it where it meets
// the coin.
vec3 die(vec3 world, vec3 face, float bezel) {
  vec3 hit=(world-center)/dieScale;
  float edge=5.;
  vec3 adj=vec3(0.);
  bevel(f0,hit,face,edge,adj);
  bevel(f1,hit,face,edge,adj);
  bevel(f2,hit,face,edge,adj);
  bevel(f3,hit,face,edge,adj);
  bevel(f4,hit,face,edge,adj);
  bevel(f5,hit,face,edge,adj);
  bevel(f6,hit,face,edge,adj);
  bevel(f7,hit,face,edge,adj);
  bevel(f8,hit,face,edge,adj);
  bevel(f9,hit,face,edge,adj);
  vec3 n=view(face);
  vec3 cut=view(normalize(face*.70-adj*.46));
  // Satin faces, each with its own slow gradient, parted by cut grooves. The
  // key light falls from above.
  vec2 at=vec2(dot(uRight,world),dot(uDown,world))-vec2(0.,center.y);
  float key=max(0.,dot(n,vec3(0.,-.772,.635)));
  float sheen=studio(2.*n.z*n.xy+at*1.15,.13);
  float facet=.13+.52*key+.50*sheen+.03*(grain(floor(hit.xy*300.))-.5);
  float bright=.28+.95*studio(2.*cut.z*cut.xy+at,.03);
  float groove=.05+.12*key;
  bright=mix(facet,bright,smoothstep(.08,.35,n.z));
  float c=mix(groove,bright,smoothstep(.013,.019,edge));
  c=mix(c,facet,smoothstep(.026,.034,edge));
  c*=mix(.40,1.,bezel);
  return metalTone(c);
}

// Distance in coin radii to the outline of the die, seen square on.
float opening(vec2 xy) {
  vec2 q=xy-center.xy;
  return max(max(abs(dot(q,vec2(-0.876246,-0.481864)))-0.848375*dieScale, abs(dot(q,vec2(0.047030,-0.998893)))-0.843598*dieScale),
    abs(dot(q,vec2(0.855257,-0.518204)))-0.849297*dieScale);
}
// Shadow of the die on the coin, softer where the light only grazes it.
float shaded(vec3 p) {
  vec3 q=(p-center)/dieScale;
  vec3 l=uEye*.81-uDown*.586;
  float lo=-20., hi=20.;
  vec3 face=vec3(0.);
  slab(f0,q,l,lo,hi,face);
  slab(f1,q,l,lo,hi,face);
  slab(f2,q,l,lo,hi,face);
  slab(f3,q,l,lo,hi,face);
  slab(f4,q,l,lo,hi,face);
  slab(f5,q,l,lo,hi,face);
  slab(f6,q,l,lo,hi,face);
  slab(f7,q,l,lo,hi,face);
  slab(f8,q,l,lo,hi,face);
  slab(f9,q,l,lo,hi,face);
  return smoothstep(0.,.75,hi-max(lo,0.));
}
// The coin is solid, and level around the die.
float depth(vec2 uv, float side) {
  float relief=opening(vec2(side,1.)*(uv*2.-1.))<0. ? 0. : texture(uStrike,uv).r;
  return base+rise*relief;
}
// Square on, the corners of the die that dip under the level part show through
// it, so the logo stays whole; they fade as the coin tilts.
float squareOn() { return smoothstep(.965,.995,abs(uEye.z)); }

// Distance in coin radii from the die where it stands on the coin. It is
// narrower there than its outline.
void foot(vec3 n, vec3 q, inout float away) {
  away=max(away,(abs(dot(n,q))-apothem)/length(n.xy));
}
float contact(vec2 xy, float side) {
  vec3 q=vec3(xy-center.xy,side*base)/dieScale;
  float away=-1.;
  foot(f0,q,away); foot(f1,q,away); foot(f2,q,away); foot(f3,q,away); foot(f4,q,away);
  foot(f6,q,away); foot(f7,q,away); foot(f8,q,away); foot(f9,q,away);
  return away*dieScale;
}

vec3 silver(vec2 uv, float side) {
  vec3 cut=texture(uStrike,uv).rgb;
  vec3 map=texture(uNormal,uv).rgb;
  vec2 xy=uv*2.-1.;
  float r=length(xy);
  // The reverse is struck with the same die, so its legend remains readable.
  vec2 plate=(vec2(615.,629.)+xy*vec2(592.,607.))/1254.;
  vec3 metal=texture(uSilver,plate).rgb;
  // Plain polished field up to the foot of the die.
  if(opening(vec2(side*xy.x,xy.y))<.004) {
    cut=vec3(0.,0.,1.);
    map=vec3(128./255.,128./255.,1.);
    metal=vec3(.6);
  }
  float ink=smoothstep(.30,.72,cut.g);
  float rim=smoothstep(.936,.95,r);
  float enamel=smoothstep(.03,.16,metal.b-metal.r)*(1.-ink)*(1.-rim);
  float mirror=map.b*(1.-ink);
  vec3 flatN=vec3((map.xy*255.-128.)/127.,0.);
  flatN.z=sqrt(max(.02,1.-dot(flatN.xy,flatN.xy)));
  vec3 n=view(vec3(side*flatN.x,flatN.y,side*flatN.z));
  // Where the point sits on screen, so a flat field still reflects a gradient.
  vec2 at=vec2(side*xy.x*uRight.x+xy.y*uRight.y, side*xy.x*uDown.x+xy.y*uDown.y);
  vec2 refl=2.*n.z*n.xy+at*.42;
  float noise=grain(floor(xy*604.))-.5;

  // Devices: blasted metal. The modelling of the original strike sets the depth
  // of the recesses, the relief normals catch the light as the coin turns.
  float luma=dot(metal,vec3(.3,.6,.1));
  float relit=frosted(n)/frosted(flatN);
  float carve=pow(luma/.80,2.15);
  float steep=smoothstep(.10,.55,length(flatN.xy));
  float crisp=studio(refl,.03);
  float t=carve*(.45*relit+.70*studio(refl,.20))
    +steep*(crisp-.38)*.44*smoothstep(.35,.75,luma)+noise*.035;

  // Rim: satin band between two polished chamfers.
  float band=.34*relit+.55*studio(refl,.12)+noise*.02;
  t*=mix(1.,cut.b*cut.b,1.-ink);
  t=mix(t,.09+.98*studio(refl,.04)*mix(.6,1.,cut.b),mirror);
  t=mix(t,mix(band,.12+1.05*crisp,steep),rim);

  // Raised lettering, polished on top.
  t=mix(t,.72+.62*studio(2.*n.z*n.xy+at*.25,.04),ink);

  // The die stands well clear of the field and shades it.
  vec3 at3=vec3(side*xy.x,xy.y,side*depth(uv,side));
  float shade=1., near=opening(at3.xy);
  if(near<.12) shade-=.42*exp(-max(0.,contact(at3.xy,side))/.022);
  if(near<.42) shade*=1.-.55*shaded(at3);
  vec3 col=metalTone(t*shade);

  // Clear enamel over crushed foil.
  float foil=grain(floor(xy*248.));
  float wave=sin(uEye.x*31.+uEye.y*23.+foil*94.);
  vec3 blue=mix(vec3(.16,.47,.72),vec3(.60,.89,.99),smoothstep(.40,.90,luma));
  blue*=.72+.40*studio(refl,.10);
  blue+=smoothstep(.80,.99,foil)*(.20+.40*max(0.,wave))+smoothstep(.55,1.,wave)*.07;
  return mix(col,blue*shade,enamel);
}

vec3 reeding(vec3 pt) {
  vec2 n=normalize(pt.xy);
  float phase=240.*atan(n.y,n.x);
  float amp=smoothstep(.1,.7,dot(n,uEye.xy));
  float groove=sin(phase)*amp;
  vec3 normal=normalize(vec3(n+vec2(n.y,-n.x)*groove*.46,0.));
  vec3 v=view(normal);
  float l=.16+.86*studio(2.*v.z*v.xy+vec2(dot(uRight,pt),dot(uDown,pt))*.25,.07)
    -.14*cos(phase)*amp+.10;
  l+=.45*smoothstep(base*.80,base*.93,abs(pt.z));
  return metalTone(l);
}
vec4 strike(vec2 s) {
  vec3 p=uRight*s.x+uDown*s.y;
  float nearest=-10.;
  vec3 color=vec3(0.);
  vec3 face=vec3(0.);
  float front=length(s)<.5 ? meet(p,face) : -20.;
  bool level=false;
  float a=max(1.e-6,dot(uEye.xy,uEye.xy));
  float b=dot(p.xy,uEye.xy);
  float disc=b*b+a*(1.-dot(p.xy,p.xy));
  if(disc>=0.) {
    float side=uEye.z<0.?-1.:1.;
    float top=(-b+sqrt(disc))/a;
    float bottom=(-b-sqrt(disc))/a;
    float cs=max(.00001,abs(uEye.z));
    float field=side*p.z;
    float z=(p.z+top*uEye.z);
    if(abs(z)<=base) {
      color=reeding(p+top*uEye);
      nearest=top;
    } else {
      float start=min(top,(base+rise-field)/cs);
      float end=max(bottom,(base-field)/cs);
      if(start>=end && front<start+.012) {
        // Bracket the first ray/surface crossing, then bisect to refine
        // the silhouette and parallax even for near edge-on viewing.
        vec2 flip=vec2(side,1.);
        vec2 origin=.5+.5*flip*p.xy;
        vec2 dir=.5*flip*uEye.xy;
        float steps=clamp(ceil(length(dir)*(start-end)*110.),2.,14.);
        float stepT=(start-end)/steps;
        float high=start;
        float low=end;
        for(int i=0;i<=14;i++) {
          if(float(i)>steps) break;
          float t=start-float(i)*stepT;
          if(field+t*cs <= depth(origin+t*dir,side)+.00001) {
            low=t;high=min(start,t+stepT);break;
          }
        }
        for(int i=0;i<3;i++) {
          float mid=(high+low)*.5;
          if (field+mid*cs>depth(origin+mid*dir,side)) high=mid;
          else low=mid;
        }
        if(field+low*cs <= depth(origin+low*dir,side)+.0001) {
          vec2 uv=origin+low*dir;
          vec2 at=vec2(side,1.)*(uv*2.-1.);
          nearest=low;
          level=opening(at)<0.;
          color=silver(uv,side);
        }
      }
    }
  }
  float whole=level ? squareOn() : 0.;
  bool proud=front>nearest;
  if(proud || (whole>0. && front>-10.)) {
    float bezel=proud ? max(whole,smoothstep(.0002,.011,front-nearest)) : 1.;
    color=mix(color,die(p+front*uEye,face,bezel),proud ? 1. : whole);
    if(proud) nearest=front;
  }
  return nearest < -2. ? vec4(0.) : vec4(clamp(color,0.,1.),1.);
}
// Rotated grid, so the outline and the fine relief stay clean while turning.
void main() {
  vec2 s=(FlutterFragCoord().xy-uCenter)/uRadius;
  vec4 sum=vec4(0.);
  if(dot(s,s)<1.06) {
    vec2 o=vec2(.125,.375)*uPixel;
    if(uSamples<2.) o=vec2(0.);
    // A loop rather than four calls, which would each be compiled in full.
    for(int i=0;i<4;i++) {
      if(float(i)>=uSamples) break;
      sum+=strike(s+o);
      o=i==1 ? vec2(-o.y,o.x) : -o;
    }
    sum/=clamp(uSamples,1.,4.);
  }
  if(uBright>.5) {
    float l=dot(sum.rgb,vec3(.35,.55,.10));
    sum*=smoothstep(mix(.86,.68,uGold),mix(1.02,.94,uGold),l);
  }
  fragColor=sum;
}
