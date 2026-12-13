import SceneKit

// 局部空间里的纹理随零件一起转动，棚灯在观察空间固定。没有 UV 或位图采样。
enum S9Finish {
    case leather, gripWrap, flatLeather, satin, bayonet, turned, outerGlass, innerGlass, pupil, anodized, display, sensor
    func make(_ base:NSColor)->SCNMaterial {
        let m=SCNMaterial()
        m.diffuse.contents=base
        m.lightingModel = .lambert
        m.isDoubleSided=true
        m.shaderModifiers = [.geometry: """
        #pragma varyings
        float3 piecePosition;
        #pragma body
        out.piecePosition = _geometry.position.xyz;
        """, .fragment: Self.studio+effect]
        if self == .innerGlass || self == .outerGlass {
            m.blendMode = .add
            m.writesToDepthBuffer=false
            m.isDoubleSided=false
        }
        return m
    }
    private static let studio="""
    #pragma body
    float3 localP = in.piecePosition;
    float3 N = normalize(_surface.normal);
    float3 V = normalize(_surface.view);
    float3 R = reflect(-V, N);
    float3 keyDir = normalize(float3(-0.45, 0.71, 0.58));
    float key = saturate(dot(keyDir,N));
    float rim = pow(1.0 - saturate(dot(N,V)), 3.0);
    float3 hashV = fract(floor(localP*4.1) * float3(0.1031,0.1030,0.0973));
    hashV += dot(hashV, hashV.yzx + 33.33);
    float grain = fract((hashV.x + hashV.y)*hashV.z) - 0.5;

    """
    private var effect:String {
        switch self {
        case .bayonet:
            // 径向车纹与金属卡爪上沿的高光。
            return """
            float2 p=localP.xz;
            float a=atan2(p.y,p.x)+R.x*0.82+R.y*0.32;
            float radius=length(p);
            float brushed=0.022*cos(radius*9.3)*(1.0-saturate(fwidth(radius)*0.95));
            float glint=pow(abs(sin(a-0.38)),9.0)*0.32+pow(abs(cos(a+0.36)),13.0)*0.17;
            float shade=0.29+0.24*key+glint+brushed+0.074*grain;
            _output.color.rgb=float3(1.0,0.969,0.916)*shade;
            """
        case .turned:
            // 车削面沿半径方向变化，镜面高光与同心刀纹分别计算。
            return """
            float2 pos=localP.xz;
            float r=length(pos);
            float a=atan2(pos.y,pos.x)+R.x*0.59+R.z*0.33;
            float brushed=0.019*cos(15.2*r)*(1.0-saturate(fwidth(r)*1.8));
            float streak=pow(abs(cos(a-0.35)),7.0)*0.25+pow(abs(sin(a)),5.0)*0.125;
            float value=0.36+0.16*key+streak+brushed+0.056*grain;
            _output.color.rgb=float3(1.0,0.99,0.98)*value;
            """
        case .satin:
            // 长条柔光箱、窄轮廓光，以及铣削面上的低对比度细纹。
            return """
            float3 albedo=_surface.diffuse.rgb;
            float across=R.x+localP.x*0.0026+0.16*R.z;
            float panel=exp(-powr(abs(across+0.46)/0.39,4.0));
            float strip=exp(-powr(abs(across-0.71)/0.108,2.0));
            float flag=exp(-powr(abs(across-0.33)/0.235,2.0));
            float top=exp(-powr(abs(R.y-0.62)/0.28,2.0));
            float z=mix(localP.y,localP.z,abs(N.y));
            float stroke=z*13.0+1.8*sin(localP.x*0.07);
            float brush=sin(stroke)*0.026*(1.0-smoothstep(0.9,3.14,fwidth(stroke)));
            float light=0.29+0.49*key+0.24*panel+0.65*strip-0.15*flag+0.38*top+0.22*rim;
            float3 reflected=mix(float3(0.87,0.93,1.0),float3(1.0,0.961,0.91),saturate(0.48+across));
            _output.color.rgb=albedo*(light+brush+grain*0.039)*reflected+0.068*(strip+rim);
            """
        case .leather,.gripWrap,.flatLeather:
            // 压纹颗粒按展开周长采样，跨机身圆角连续。邻近两颗粒的距离差给出沟槽。
            return """
            float2 p = \(self == .leather ? "float2(localP.x + 0.94*localP.y, localP.z)" : self == .gripWrap ? "float2(atan2(localP.x+158.0,localP.z-40.0)*78.0,localP.y)" : "localP.xy");
            p *= float2(0.235,0.35);
            p += float2(0.13*sin(p.y*2.8+0.3*p.x),0.095*sin(p.x*2.7));
            p.y += p.x*0.225 + 0.23*sin(p.x*0.9+p.y*0.38);
            float2 cell = floor(p);
            float d1=10.0, d2=10.0;
            float2 v1=float2(0.0),v2=float2(0.0);
            for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
                float2 offset = float2(float(i),float(j));
                float3 q = fract((cell+offset).xyx*float3(0.1031,0.1030,0.0973));
                q += dot(q,q.yzx+33.33);
                float2 delta = offset + 0.1 + fract((q.xx+q.yz)*q.zy)*0.8 - fract(p);
                float d=dot(delta,delta);
                if (d<d1) {d2=d1;v2=v1;d1=d;v1=delta;}
                else if (d<d2) {d2=d;v2=delta;}
            }
            float valley=sqrt(d2)-sqrt(d1);
            float pebble=smoothstep(0.0,0.25,valley);
            float edge=dot(v1-v2,float2(-0.38,0.91))*exp(-abs(valley-0.11)*14.0);
            float detail=saturate(1.28-length(fwidth(p))*0.44);
            float light=0.60+key*0.59+0.7*rim;
            float pebbleLight=dot(v1,float2(0.54,-0.73));
            float emboss=mix(1.0,0.58+pebble*0.45+edge*0.73+pebbleLight*0.51+grain*0.24,detail);
            float3 ridge=normalize(N+float3(v1*0.38,0.0)*detail);
            float spec=pow(saturate(dot(normalize(V+keyDir),ridge)),18.0);
            float wrap=exp(-powr(abs(R.x+0.46+localP.x*0.002)/0.39,2.0));
            float lateral=exp(-powr(abs(R.x+0.86)*3.1,2.0));
            float occlusion=\(self == .leather ? "0.65+0.35*smoothstep(108.0,128.0,length(float2(localP.x-47.0,localP.z-16.0)))" : "1.0");
            _output.color.rgb = (float3(0.012,0.0122,0.013)*light+wrap*0.006+spec*0.017+rim*0.021+lateral*0.012)*max(0.14,emboss)*occlusion;
            """
        case .outerGlass,.innerGlass:
            // 观察空间中的柔光箱在两个不同曲率的界面上各反射一次。
            // 光圈和遮光环是实际的下层几何。此处只累加两层膜的反射能量。
            return """
            float inner=\(self == .innerGlass ? "1.0":"0.0");
            float cosine=saturate(dot(N,V));
            float fresnel=0.024+0.976*pow(1.0-cosine,5.0);
            float2 uv=localP.xy/mix(55.5,41.0,inner);
            float radius=length(uv);
            float falloff=1.0-smoothstep(0.88,1.025,radius);
            float2 h=R.xy/(1.0+max(0.0,R.z)*0.26);
            float2 skew=float2(0.89*h.x-0.456*h.y,0.456*h.x+0.89*h.y);
            // 三块矩形柔光箱由离轴反射方向采样，内层曲率相反，产生独立移动的虚像。
            float2 box=skew-float2(-0.52,0.177);
            float2 edge=abs(box)-float2(0.139,0.046);
            float pane=1.0-smoothstep(-0.014,0.018,max(edge.x,edge.y));
            float seam=smoothstep(0.004,0.012,abs(box.x+0.049));
            float halo=exp(-dot(box*float2(4.3,7.0),box*float2(4.3,7.0)));
            float2 stripe=skew-float2(0.59,-0.12);
            float side=exp(-powr(abs(stripe.x)*28.0,4.0)-powr(abs(stripe.y)*4.6,6.0));
            float2 soft=skew+float2(0.77,0.41);
            float strip=exp(-powr(abs(soft.x)*8.5,6.0)-powr(abs(soft.y)*31.0,4.0));
            float2 pin=h-float2(-0.37,0.48);
            float glint=exp(-dot(pin,pin)*800.0);
            float3 film=mix(float3(0.10,0.39,0.39),float3(0.27,0.115,0.36),
                            smoothstep(-0.87,0.89,uv.x-uv.y+inner*0.3));
            float rimBand=exp(-powr(abs(radius-0.91)*49.0,2.0));
            // 斜入射时镀膜的偏色随观察方向移动，保留暗部的光圈轮廓。
            float shift=smoothstep(0.18,0.74,1.0-cosine);
            film=mix(film,film.gbr,shift*0.38);
            float reflection=0.50+0.50*smoothstep(0.09,0.60,radius);
            float3 lights=mix(float3(0.68,0.88,0.99),float3(1.0,0.69,0.32),inner);
            float3 energy=lights*(0.51*pane*(0.45+0.55*seam)+0.46*glint+0.19*strip)
                +film*(0.215*halo+0.125*side+0.031*rimBand+0.013*radius);
            float2 back=R.xy+float2(0.94,-0.16);
            float flag=exp(-dot(back*float2(7.0,2.8),back*float2(7.0,2.8)));
            float grazing=smoothstep(0.03,0.48,fresnel);
            energy=energy*smoothstep(-0.52,0.18,R.z)+film*flag*(0.081+0.15*grazing);
            energy+=film*(0.10*grazing+0.017*radius*radius+0.042*halo);
            // 曲面薄膜的光程差随入射角和径向厚度变化。内外镜片的边光错开。
            float path=cosine*(8.8+radius*radius*0.73)+inner*1.45;
            float3 coat=0.5+0.5*cos(float3(4.2,5.1,6.3)*path);
            float2 sweep=skew+float2(0.31-0.12*inner,0.24);
            float softbox=exp(-powr(abs(sweep.x+0.36*sweep.y)*2.4,4.0)-powr(abs(sweep.y)*8.8,2.0));
            float edgeLight=exp(-powr(abs(radius-0.855+inner*0.08)*83.0,2.0))*saturate(0.28+skew.y-skew.x);
            energy+=(0.20+0.80*coat)*float3(0.21,0.53,0.61)*(0.017+0.19*softbox+0.14*edgeLight);
            _output.color.rgb=energy*reflection*mix(1.0,0.44,inner)*falloff;
            """
        case .pupil:
            return """
            float2 p=localP.xy/17.0;
            float2 shift=R.xy*0.31;
            float2 blue=p+float2(-0.21,0.20)+shift;
            float2 green=p+float2(0.32,-0.33)-shift;
            float2 gold=p+float2(0.19,-0.09)+shift*0.42;
            float3 energy=float3(0.0012,0.0013,0.0022);
            energy+=float3(0.006,0.015,0.045)*exp(-dot(blue,blue)*9.8);
            energy+=float3(0.004,0.035,0.023)*exp(-dot(green,green)*12.0);
            energy+=float3(0.14,0.092,0.047)*exp(-dot(gold,gold)*225.0);
            _output.color.rgb=energy*(1.0-smoothstep(0.7,1.0,length(p)));
            """
        case .anodized:
            return """
            float2 p=localP.xz;
            float lathe=length(p)*10.2;
            float fine=0.5+0.5*cos(lathe)*(1.0-smoothstep(0.8,3.14,fwidth(lathe)));
            float roll=smoothstep(-1.0,1.0,N.y+N.z*0.35);
            float sheen=exp(-powr(abs(R.x+0.64)/0.34,2.0))*smoothstep(-0.42,0.56,R.y);
            float3 base=_surface.diffuse.rgb*(0.44+key*0.73+0.52*roll+grain*0.16+fine*0.035);
            float panel=exp(-powr(abs(R.x-0.28)*4.6,2.0)-powr(abs(R.y-0.72)*3.6,4.0));
            float edge=exp(-powr(abs(R.x+0.86)*10.0,2.0))*smoothstep(-0.39,0.41,R.y);
            float rollOff=exp(-powr(abs(R.y-0.51+R.x*0.14)*3.7,2.0));
            float skim=exp(-powr(abs(R.y+0.77)*12.0,2.0));
            float3 finish=base*(0.82+0.21*rollOff);
            _output.color.rgb=finish+(0.024*sheen+0.062*rim+0.047*panel+0.029*edge+0.012*rollOff+0.008*skim)*float3(0.91,0.95,1.0);
            """
        case .display:
            return """
            float band=smoothstep(-0.6,0.7,R.x-localP.x*0.004+localP.y*0.003);
            _output.color.rgb = float3(0.006,0.008,0.013)+float3(0.009,0.013,0.021)*band+rim*0.09;
            """
        case .sensor:
            return """
            float2 uv=localP.xy/float2(56.5,37.5);
            float edge=max(abs(uv.x),abs(uv.y));
            float phase=uv.y*0.38+uv.x*0.31+R.x*1.45+R.y*1.1;
            float3 teal=float3(0.0015,0.071,0.103)*(0.91+0.26*cos(phase*3.4));
            float3 violet=float3(0.047,0.025,0.103)*smoothstep(0.9,2.15,abs(phase));
            float3 filter=teal+violet+float3(0.003,0.009,0.046)*smoothstep(0.53,0.94,edge);
            _output.color.rgb=filter*(1.0-0.63*smoothstep(0.89,1.0,edge));
            """
        }
    }
}
