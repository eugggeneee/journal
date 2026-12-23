package eugggeneee.journal;

import android.graphics.*;
import org.json.*;
import java.util.*;
import static java.lang.Math.*;

/** Settled, resize-aware geometry from lib/ui/home/day_bar.dart. No separate progress bar.
 * The launcher owns updates, so the exact settled state is drawn, never a fake looping animation. */
final class JournalDayRailV2 {
    static final class Part { int number;long start,end,ba,be;float x,width,gap;boolean active;
        Part(int n,long s,long e){number=n;start=s;end=e;} boolean pause(){return number==0;}}
    static List<Part> geometry(JSONArray slots,long now,float width){
        ArrayList<Part> timed=new ArrayList<>(),parts=new ArrayList<>();Set<Integer> seen=new HashSet<>();
        for(int i=0;i<slots.length();i++){JSONObject s=slots.optJSONObject(i);if(s==null)continue;int n=s.optInt("number");long a=s.optLong("startMs"),b=s.optLong("endMs");if(n<1||!seen.add(n)||a<=0||b<=a)continue;Part p=new Part(n,a,b);p.ba=s.optLong("breakStartMs");p.be=s.optLong("breakEndMs");if(p.ba<=a||p.be<=p.ba||p.be>=b){p.ba=0;p.be=0;}timed.add(p);}
        if(timed.isEmpty()||width<=0)return parts;timed.sort(Comparator.comparingLong(p->p.start));long prior=0;int active=-1;
        for(Part p:timed){if(prior>0&&prior<p.start)parts.add(new Part(0,prior,p.start));for(Part q:timed)if(q!=p&&p.ba>0&&q.start<p.be&&q.end>p.ba){p.ba=0;p.be=0;}parts.add(p);prior=max(prior,p.end);}
        int n=parts.size();double gap=min(3,width/(n*9.0)),available=width-gap*(n-1),wanted=0,sum=0;double[] w=new double[n],floor=new double[n],weights=new double[n];
        for(int i=0;i<n;i++){Part p=parts.get(i);if(active<0&&now>=p.start&&now<p.end){active=i;p.active=true;}double mins=(p.end-p.start)/60000.;if(p.pause()){w[i]=min(25,max(9,7+.48*mins));wanted+=w[i];}else{weights[i]=max(12,min(120,mins));sum+=weights[i];}}
        double budget=min(wanted,max(available*.12,available-timed.size()*48)),usable=available-budget,mn=min(48,usable/timed.size()),flex=max(0,usable-mn*timed.size()),x=0;
        for(int i=0;i<n;i++){Part p=parts.get(i);w[i]=i==n-1?width-x:p.pause()?w[i]*budget/wanted:mn+flex*weights[i]/sum;floor[i]=p.pause()?min(7,w[i]*.80):w[i]>=48?48:min(w[i],max(24,w[i]*.84));x+=w[i]+gap;}
        if(active>=0){double need=parts.get(active).pause()?min(12,w[active]*.58):min(30,w[active]*.24);for(int r=0;r<n&&need>.001;r++){double total=0,taken=0;for(int i=0;i<n;i++){weights[i]=(i==active||w[i]-floor[i]<.001)?0:1/pow(abs(i-active),1.45);total+=weights[i];}if(total==0)break;for(int i=0;i<n;i++){double a=min(max(0,w[i]-floor[i]),need*weights[i]/total);w[i]-=a;taken+=a;}w[active]+=taken;need-=taken;}}
        x=0;for(int i=0;i<n;i++){Part p=parts.get(i);p.x=(float)x;p.width=(float)w[i];p.gap=i==n-1?0:(float)gap;x+=w[i]+gap;}return parts;
    }
    static int blend(int a,int b,double t){return Color.rgb((int)round(Color.red(a)*(1-t)+Color.red(b)*t),(int)round(Color.green(a)*(1-t)+Color.green(b)*t),(int)round(Color.blue(a)*(1-t)+Color.blue(b)*t));}
    static double luminance(int c){double[] v={Color.red(c)/255.,Color.green(c)/255.,Color.blue(c)/255.};for(int i=0;i<3;i++)v[i]=v[i]<=.04045?v[i]/12.92:pow((v[i]+.055)/1.055,2.4);return v[0]*.2126+v[1]*.7152+v[2]*.0722;}
    static Bitmap paint(List<Part> ps,float w,float h,float scale,long now,int bg,int fg,int pauseBg,int pauseFg,boolean full){
        Bitmap b=Bitmap.createBitmap(max(1,round(w*scale)),max(1,round(h*scale)),Bitmap.Config.ARGB_8888);
        Canvas c=new Canvas(b);c.scale(b.getWidth()/w,b.getHeight()/h);Paint p=new Paint(1);double lo=0,hi=.38,label=luminance(fg);
        for(int i=0;i<9;i++){double t=(lo+hi)/2,lum=luminance(blend(bg,fg,t));if((max(label,lum)+.05)/(min(label,lum)+.05)>=4.5)lo=t;else hi=t;}
        int fill=blend(bg,fg,lo),quiet=blend(bg,fill,.53),done=blend(bg,fill,.84),breakBase=blend(bg,pauseBg,.74);
        for(int i=0;i<ps.size();i++){Part s=ps.get(i);boolean gap=s.pause(),f=s.active;float sh=(gap?(full?16:13):(full?28:23))+(f?5:0),top=(h-sh)/2,bottom=top+sh;
            int base=now>=s.end?done:gap?breakBase:quiet;float[] r={gap?(f?7:5):f?16:i==0?16:11,gap?(f?11:9):f?9:i==ps.size()-1?16:6,gap?(f?7:5):f?13:i==ps.size()-1?16:6,gap?(f?11:9):f?9:i==0?16:11};float[] radii=new float[8];for(int j=0;j<4;j++)radii[2*j]=radii[2*j+1]=min(s.width/2,r[j]);
            RectF box=new RectF(s.x,top,s.x+s.width,bottom);Path shape=new Path();shape.addRoundRect(box,radii,Path.Direction.CW);p.setColor(base);p.setStyle(Paint.Style.FILL);c.drawPath(shape,p);
            c.save();c.clipPath(shape);if(f&&now>s.start){p.setColor(gap?blend(breakBase,pauseFg,.25):fill);c.drawRect(s.x,top,s.x+s.width*(now-s.start)/(s.end-s.start),bottom,p);}
            if(s.ba>s.start&&s.width>=12){float a=(float)(s.ba-s.start)/(s.end-s.start),z=(float)(s.be-s.start)/(s.end-s.start);boolean inner=now>=s.ba&&now<s.be;float center=s.x+max(5.5f,min(s.width-5.5f,(a+z)/2*s.width)),mw=min(s.width-4,max(5,min(19,(z-a)*s.width))+(inner?3:0));float mh=2.5f+(inner?1.1f:0);p.setColor(inner?blend(pauseBg,fg,.31):blend(base,pauseBg,.79));c.drawRoundRect(center-mw/2,bottom-3.8f-mh/2,center+mw/2,bottom-3.8f+mh/2,2,2,p);}
            c.restore();if(f&&s.width>=4){box.inset(.65f,.65f);for(int k=0;k<8;k++)radii[k]=max(0,radii[k]-.65f);Path ring=new Path();ring.addRoundRect(box,radii,Path.Direction.CW);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.3f);p.setColor(gap?blend(pauseBg,fg,.45):fg);p.setAlpha(209);c.drawPath(ring,p);p.setStyle(Paint.Style.FILL);}
            if(gap){p.setColor(now>=s.end?blend(pauseFg,fg,.36):pauseFg);c.drawCircle(s.x+s.width/2,h/2,min(1.5f,s.width/5),p);}
        }return b;
    }
}
