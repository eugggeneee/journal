package eugggeneee.journal;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.Build;
import android.text.*;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;
import java.util.*;
import org.json.*;
import static java.lang.Math.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

public final class JournalWidgetRenderV2 {
    private static final String[] BG={"3A4279","E4E6FF","000000","24252C","00504A","72374A","57366B","1F3B2C"},FG={"DDE1FF","2B3470","DDE1FF","E3E1E9","9EF2E6","FFD9E0","F6D9FF","C4EFD0"};
    private static int res(Context c,String type,String name){return c.getResources().getIdentifier(name,type,c.getPackageName());}
    static PendingIntent open(Context c,int id,String route){
        Intent i=new Intent().setClassName(c,c.getPackageName()+".MainActivity").setAction("eugggeneee.journal.OPEN_WIDGET_V2")
                .setData(new Uri.Builder().scheme("journal-widget").authority("open").appendPath(""+id).appendPath(route).build())
                .putExtra("journal.widget",route).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP);
        return PendingIntent.getActivity(c,id,i,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
    }
    static void visible(RemoteViews v,int id,boolean yes){v.setViewVisibility(id,yes?View.VISIBLE:View.GONE);}
    static int ui(Context c,float d){return max(0,round(d*c.getResources().getDisplayMetrics().density));}
    static int style(Context c,String theme,String role){return res(c,"drawable","v2_"+theme.toLowerCase(Locale.ROOT)+"_"+role);}
    static String theme(JSONObject o){String n=o.optString("color","dark");return Arrays.asList(COLORS).contains(n)?n:"dark";}
    static int[] palette(Context c,String name){
        int i=Arrays.asList(COLORS).indexOf(name);if(i<0)i=0;
        if(i==7&&Build.VERSION.SDK_INT>=31)return new int[]{c.getColor(android.R.color.system_accent1_800),c.getColor(android.R.color.system_accent1_100),c.getColor(android.R.color.system_accent3_700),c.getColor(android.R.color.system_accent3_200)};
        int b=Color.parseColor("#"+BG[i]),f=Color.parseColor("#"+FG[i]);return new int[]{b,f,i==1?0xffffd8e6:0xff633752,i==1?0xff542735:0xffffd9e8};
    }
    static void text(RemoteViews v,int id,String value,int color){v.setTextViewText(id,value);v.setTextColor(id,color);visible(v,id,!value.isEmpty());}
    private static final HashMap<String,Typeface> faces=new HashMap<>();
    static synchronized Typeface face(Context c){if(!faces.containsKey("body")){int id=res(c,"font","journal_roboto_flex");Typeface t=Typeface.DEFAULT;if(Build.VERSION.SDK_INT>=26&&id!=0)t=c.getResources().getFont(id);faces.put("body",t);}return faces.get("body");}
    private static float spPx(Context c,float size){return TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,size,c.getResources().getDisplayMetrics());}
    private static float textWidthDp(Context c,String s,int size){TextPaint p=new TextPaint(1);p.setTypeface(face(c));p.setTextSize(spPx(c,size));return p.measureText(s)/c.getResources().getDisplayMetrics().density;}
    /** Try a complete single line at successively smaller reasonable sizes before wrapping. */
    private static int fittedSize(Context c,String s,float avail,float maxH,int start,int min,boolean bold){
        if(s.isEmpty())return start;TextPaint p=new TextPaint(1);p.setTypeface(bold?Typeface.create(face(c),Typeface.BOLD):face(c));int w=max(1,ui(c,avail)),h=ui(c,maxH);
        for(int lines=1;lines<=2;lines++){for(int sz=start;sz>=(lines==1?max(min,start-3):min);sz--){p.setTextSize(spPx(c,sz));
            StaticLayout l=StaticLayout.Builder.obtain(s,0,s.length(),p,w).setIncludePad(false).setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(android.text.Layout.HYPHENATION_FREQUENCY_NONE).build();
            if(l.getLineCount()<=lines&&l.getHeight()<=h)return sz;}}
        return -1;
    }
    static String fit(Context c,RemoteViews views,int id,String s,float avail,float maxH,int start,int min,boolean title){
        int size=fittedSize(c,s,avail,maxH,start,min,title);views.setTextViewTextSize(id,TypedValue.COMPLEX_UNIT_SP,size<0?min:size);views.setContentDescription(id,s);return size>=0?s:title?"Открыть подробнее":"Открыть запись";
    }
    private static String symbol(String k){switch(k){case "tasks":return "✓";case "grades":return "★";case "absences":return "◷";case "schedule":return "▦";case "actions":return "+";case "week":return "Пн";default:return "◷";}}
    /** A scalar grade/absence/task ratio, deliberately distinct from the DayBar. */
    private static Bitmap measureBar(Context c,float width,double fraction,int bg,int fg,float factor){
        float den=max(1f,min(2f,c.getResources().getDisplayMetrics().density))*factor;int w=max(1,round(width*den)),h=max(1,round(9*den));Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);Canvas cv=new Canvas(b);Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);float center=h*.5f,r=1.6f*den,top=center-r,bottom=center+r;
        p.setColor(fg);p.setAlpha(55);cv.drawRoundRect(0,top,w,bottom,r,r,p);float v=(float)Math.max(0,Math.min(1,fraction));if(v>0){p.setAlpha(255);cv.drawRoundRect(0,top,Math.max(1,w*v),bottom,r,r,p);}return b;
    }
    static String[] refreshFeedback(Context c,String day,long now){
        JSONObject state=object(c.getSharedPreferences("journal.widgets.v2.refresh",0).getString(day,""));
        long age=now-state.optLong("at",0);String status=state.optString("status","");
        if(age>=0&&status.equals("loading")&&age<50000)return new String[]{"…","Проверяем расписание"};
        if(age>=0&&age<7000){if(status.equals("updated"))return new String[]{"✓","Расписание обновлено"};if(status.equals("unchanged"))return new String[]{"✓","Расписание не изменилось"};if(status.equals("unavailable")||status.equals("error"))return new String[]{"!","Не удалось обновить расписание"};}
        return new String[]{"↻","Обновить расписание"};
    }
    public static RemoteViews render(Context c,int id,String kind,float width,float height,boolean lock,long now){
        return bounded(c,id,kind,width,height,lock,now,Long.MAX_VALUE);
    }
    static RemoteViews bounded(Context c,int id,String kind,float width,float height,boolean lock,long now,long bitmapBudget){
        return compose(c,id,kind,width,height,lock,now,options(c,id),true,bitmapBudget);
    }
    /** A configuration draft never touches saved preferences and must not launch links or background work. */
    static RemoteViews preview(Context c,int id,String kind,float width,float height,boolean lock,long now,JSONObject draft){
        return compose(c,id,kind,width,height,lock,now,validateConfig(draft),false,Long.MAX_VALUE);
    }
    private static RemoteViews compose(Context c,int id,String kind,float width,float height,boolean lock,long now,JSONObject opts,boolean interactive,long bitmapBudget){
        float w=max(48,min(width,1400)),h=max(42,min(height,1600));boolean strict=lock||opts.optBoolean("hidePersonal");JSONObject snap=snapshot(c,strict,now);
        JournalWidgetModelV2 m=JournalWidgetModelV2.build(snap,opts,kind,now,strict);float scale=c.getResources().getConfiguration().fontScale;
        boolean small=h<110||w<132,wide=!small&&w>=280&&h<235,panel=!small&&!wide&&(h<250||w<240);String layout=small?"small":wide?"wide":panel?"panel":"tall";
        RemoteViews v=new RemoteViews(c.getPackageName(),res(c,"layout","v2_widget_"+layout));String theme=theme(opts);int[] colors=palette(c,theme);int bg=colors[0],fg=colors[1];float pad=small?8:12;
        v.setInt(android.R.id.background,"setBackgroundResource",style(c,theme,"surface"));v.setViewPadding(R.id.v2_body,ui(c,pad),ui(c,pad),ui(c,pad),ui(c,pad));
        boolean art=!strict&&opts.optBoolean("illustration",true);visible(v,R.id.v2_art,art);
        // A responsive update shares the display's bitmap byte budget across every member.
        // Only downsample decoration/rail bitmaps when necessary. Text and geometry remain native.
        float motifScale=min(1f,220f/max(w,h)),density=min(2f,max(1f,c.getResources().getDisplayMetrics().density));
        double bound=4*((art?(w*motifScale+1)*(h*motifScale+1):0)+(w*density+1)*(47*density+2));
        float factor=(float)Math.min(1,Math.sqrt(Math.max(1,bitmapBudget*.90)/Math.max(1,bound)));motifScale*=factor;
        if(art){int bw=max(1,round(w*motifScale)),bh=max(1,round(h*motifScale));Bitmap b=Bitmap.createBitmap(bw,bh,Bitmap.Config.ARGB_8888);Canvas cv=new Canvas(b);float radius=c.getResources().getDimension(R.dimen.v2_widget_radius)/c.getResources().getDisplayMetrics().density;Path edge=new Path();edge.addRoundRect(0,0,bw,bh,radius*bw/w,radius*bh/h,Path.Direction.CW);cv.clipPath(edge);JournalWidgetMotif.INSTANCE.draw(cv,0,0,bw,bh,fg);v.setImageViewBitmap(R.id.v2_art,b);}
        if(interactive)v.setOnClickPendingIntent(android.R.id.background,open(c,id,m.route));
        float bodyW=w-2*pad,sw=wide?bodyW*.5f:bodyW;boolean refresh=!small&&!strict&&!m.refreshDay.isEmpty()&&sw>=225&&h>=142;
        String nm=m.number;if(m.unit.equals("≈")&&!nm.isEmpty())nm="≈"+nm;
        String badge=small&&!nm.isEmpty()?nm:!m.badge.isEmpty()?m.badge:symbol(kind);
        v.setInt(R.id.v2_badge,"setBackgroundResource",style(c,theme,"badge"));text(v,R.id.v2_badge,badge,bg);v.setContentDescription(R.id.v2_badge,null);
        String secondary=(m.unit.equals("≈")?"":m.unit.isEmpty()?"":m.unit+" · ")+m.detail;
        float tw=max(30,sw-(small?56:38)-(refresh?48:0));
        float titleH=small?max(25,h-2*pad):min(90,max(48,h*.27f));int first=small?15:wide?16:18;
        boolean noBadge=!m.title.isEmpty()&&fittedSize(c,m.title,tw,titleH,first,10,true)<0;if(noBadge){visible(v,R.id.v2_badge,false);tw+=small?48:32;}
        String title=fit(c,v,R.id.v2_title,m.title,tw,titleH,first,10,true);text(v,R.id.v2_title,title,fg);
        if(small){if(!noBadge&&fittedSize(c,secondary,tw,max(20,h*.43f),12,10,false)<0)secondary=m.detail.contains(" · ")?"До "+m.detail.substring(m.detail.lastIndexOf(" · ")+3):m.detail; if(noBadge&&!nm.isEmpty()){
            // Never remove the only countdown or metric just to make space for a full title.
            String event=m.detail.split(" · ",2)[0];secondary=m.timed?nm+(nm.contains(":")?"":" мин")+" "+event:nm+(m.unit.isEmpty()||m.unit.equals("≈")?"":" "+m.unit);
            if(h<63||fittedSize(c,m.title,tw,h*.55f,first,10,true)<0){text(v,R.id.v2_title,fit(c,v,R.id.v2_title,secondary,tw,max(32,h*.65f),16,10,true),fg);text(v,R.id.v2_detail,"",fg);v.setContentDescription(android.R.id.background,m.title+". "+secondary);return v;}
        }if(nm.length()>=4)v.setTextViewTextSize(R.id.v2_badge,TypedValue.COMPLEX_UNIT_SP,max(10,min(16,54/nm.length()))/max(1,scale));boolean titleNeedsSpace=h<63||fittedSize(c,m.title,tw,h*.5f,first,10,true)<0;text(v,R.id.v2_detail,titleNeedsSpace?"":fit(c,v,R.id.v2_detail,secondary,tw,max(20,h*.43f),12,10,false),fg);return v;}
        float numberSize=min(m.timed?(wide?44:56):(wide?31:40), max(20,(sw*.55f)/max(1,nm.length())*1.35f))/max(1,scale);
        float facts=max(48,sw-(nm.isEmpty()?0:min(sw*.56f,nm.length()*numberSize*.9f))-20);String unit=m.unit.equals("≈")?"":m.unit;
        text(v,R.id.v2_unit,unit,fg);v.setInt(R.id.v2_unit,"setBackgroundResource",style(c,theme,"row"));
        float factH=max(45,min(h*.30f,96));boolean fullFact=!m.detail.isEmpty()&&fittedSize(c,m.detail,facts,factH,12,10,false)<0;
        int factId=fullFact?R.id.v2_detail_full:R.id.v2_detail;visible(v,fullFact?R.id.v2_detail:R.id.v2_detail_full,false);float targetW=fullFact?sw-14:facts;
        String fact=m.detail;if(fittedSize(c,fact,targetW,factH,12,10,false)<0&&fact.contains(" · "))fact="До "+fact.substring(fact.lastIndexOf(" · ")+3);
        text(v,factId,fit(c,v,factId,fact,targetW,factH,12,10,false),bg);v.setContentDescription(factId,m.detail);v.setInt(factId,"setBackgroundResource",style(c,theme,"sel"));
        boolean showScale=m.scaleValue>=0&&Double.isFinite(m.scaleValue)&&h>=136;visible(v,R.id.v2_value_scale,showScale);if(showScale){v.setImageViewBitmap(R.id.v2_value_scale,measureBar(c,sw,m.scaleValue,bg,fg,factor));v.setContentDescription(R.id.v2_value_scale,m.scaleDescription);}

        String kicker=m.kicker;if(kicker.contains(" · ауд. ")&&textWidthDp(c,kicker,12)>tw){String[] head=kicker.split(" · ауд. ",2);String rooms=head[1];kicker=rooms.contains(" / ")?head[0]+" · "+JournalWidgetModelV2.counted(rooms.split(" / ").length,"кабинет","кабинета","кабинетов"):head[0];}if(textWidthDp(c,kicker,12)>tw&&kicker.contains(" · "))kicker=kicker.split(" · ",2)[0];text(v,R.id.v2_kicker,kicker.equals(m.title)?"":kicker,fg);text(v,R.id.v2_number,m.timed?"":nm,fg);text(v,R.id.v2_countdown,m.timed?nm:"",fg);v.setTextViewTextSize(m.timed?R.id.v2_countdown:R.id.v2_number,TypedValue.COMPLEX_UNIT_SP,numberSize);
        String extra=m.consistency.isEmpty()?m.stats:m.consistency+(m.stats.isEmpty()?"":" · "+m.stats);
        boolean tiles=!panel&&!wide&&h>=310&&w>=245&&scale<=1.55f&&kind.equals("now")&&!strict&&!m.stats.isEmpty();visible(v,R.id.v2_metric_tiles,tiles);
        if(tiles)for(int i=0;i<3;i++){int tile=res(c,"id","v2_tile_"+i),lab=res(c,"id","v2_tile_label_"+i),val=res(c,"id","v2_tile_value_"+i);visible(v,tile,!m.metricValues[i].isEmpty());v.setInt(tile,"setBackgroundResource",style(c,theme,"row"));text(v,lab,new String[]{"Средний балл","Пропуски","Задания"}[i],fg);text(v,val,m.metricValues[i],fg);}
        text(v,R.id.v2_stats,(!panel&&!wide&&h>=310)?(tiles?m.consistency:extra):"",fg);
        boolean rail=m.rail&&sw>=117&&h>=(wide?175:205)*min(1.7f,scale);visible(v,R.id.v2_rail,rail);
        if(rail){List<JournalDayRailV2.Part> parts=JournalDayRailV2.geometry(m.slots,now,sw);boolean full=!wide&&!panel;
            if(parts.isEmpty())visible(v,R.id.v2_rail,false);else{
                int[] railTone=theme.equals("dark")?new int[]{0xff374379,0xffdde1ff,0xff5c3d56,0xffffd7f3}:theme.equals("light")?new int[]{0xffccd4f6,0xff374379,0xffffd7f3,0xff5c3d56}:colors;
                float d=density*factor;v.setImageViewBitmap(R.id.v2_rail_art,JournalDayRailV2.paint(parts,sw,38,d,now,railTone[0],railTone[1],railTone[2],railTone[3],full));
                StringBuilder desc=new StringBuilder("Ход дня");v.removeAllViews(R.id.v2_rail_labels);for(JournalDayRailV2.Part p:parts){
                    RemoteViews lab=new RemoteViews(c.getPackageName(),R.layout.v2_rail_label);lab.setTextColor(R.id.v2_rail_label,railTone[1]);
                    int n=ui(c,p.x+p.width+p.gap)-ui(c,p.x);lab.setInt(R.id.v2_rail_label,"setWidth",n);lab.setViewPadding(R.id.v2_rail_label,0,0,ui(c,p.gap),0);
                    lab.setTextViewText(R.id.v2_rail_label,p.pause()?"":""+p.number);lab.setTextViewTextSize(R.id.v2_rail_label,TypedValue.COMPLEX_UNIT_SP,min(14,p.width*.7f)/max(1,scale));v.addView(R.id.v2_rail_labels,lab);
                    if(!p.pause())desc.append(", ").append(p.number).append("-я пара").append(p.active?", сейчас":"");
                }v.setContentDescription(R.id.v2_rail,desc.toString());
            }}
        visible(v,R.id.v2_refresh,refresh);if(refresh){String[] feedback=refreshFeedback(c,m.refreshDay,now);v.setInt(R.id.v2_refresh,"setBackgroundResource",style(c,theme,"row"));v.setViewPadding(R.id.v2_refresh,ui(c,5),0,ui(c,5),0);v.setTextViewText(R.id.v2_refresh,feedback[0]);v.setTextColor(R.id.v2_refresh,fg);if(interactive)v.setOnClickPendingIntent(R.id.v2_refresh,JournalWidgetV2Provider.refresh(c,id,m.refreshDay));v.setContentDescription(R.id.v2_refresh,feedback[1]+": "+JournalWidgetModelV2.caption(m.refreshDay));}
        int used=wide?0:(nm.isEmpty()?92:112)+(rail?38:0)+(showScale?9:0)+(fullFact?28:0)+(tiles?45:extra.isEmpty()?0:22);float rowH=(h-24-used);
        int limit=wide?min(3,(int)(h-22)/(int)max(39,39*scale)):min(kind.equals("week")?7:4,max(0,(int)(rowH/max(39,40*scale))));
        if(panel&&w<245&&h<=225)limit=0;
        if(kind.equals("actions")&&limit<3&&!small){
            // Preserve all three independent actions even when the primary counter will not fit.
            visible(v,R.id.v2_metric,false);limit=3;
        }
        List<JournalWidgetModelV2.Row> rows=new ArrayList<>(m.rows);
        if(kind.equals("now")){JournalWidgetModelV2.Phase ph=JournalWidgetModelV2.phase(obj(obj(snap,"days"),day(now)),now,opts.optBoolean("countBreaks",true));if(ph.valid){java.util.ArrayList<JournalWidgetModelV2.Row> next=new java.util.ArrayList<>();int n=min(rows.size(),m.slots.length());for(int i=0;i<n;i++){JSONObject slot=m.slots.optJSONObject(i);if(slot!=null&&slot.optLong("startMs")>now&&(!ph.before||ph.first==null||slot.optInt("number")!=ph.first.optInt("number")))next.add(rows.get(i));}rows=next;}}
        if(kind.equals("week")&&limit>0&&limit<rows.size()){
            int selected=0;for(int j=0;j<rows.size();j++)if(rows.get(j).selected){selected=j;break;}
            int begin=max(0,min(rows.size()-limit,selected-1));rows=rows.subList(begin,begin+limit);
        }
        v.removeAllViews(R.id.v2_rows);int count=min(limit,rows.size());visible(v,R.id.v2_rows,count>0);
        float rw=wide?bodyW*.5f-8:bodyW;
        for(int i=0;i<count;i++){JournalWidgetModelV2.Row r=rows.get(i);
            RemoteViews cell=new RemoteViews(c.getPackageName(),R.layout.v2_widget_row);int ink=r.selected?bg:fg;
            cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,r.selected?"sel":"row"));text(cell,R.id.v2_lead,r.lead,ink);
            boolean tail=rw>195&&!r.tail.isEmpty();float lead=r.lead.isEmpty()?0:textWidthDp(c,r.lead,12)+5,twTail=textWidthDp(c,r.tail,11)+3,avail=rw-15-lead-(tail?twTail:0);float rh=max(40,min(64,46*scale));
            if(tail&&fittedSize(c,r.text,avail,rh,15,10,false)<0){tail=false;avail+=twTail;}
            if(lead>0&&fittedSize(c,r.text,avail,rh,15,10,false)<0){visible(cell,R.id.v2_lead,false);avail+=lead;}
            text(cell,R.id.v2_tail,tail?r.tail:"",ink);text(cell,R.id.v2_row_title,fit(c,cell,R.id.v2_row_title,r.text,max(38,avail),rh,15,10,false),ink);cell.setContentDescription(R.id.v2_row,r.lead+". "+r.text+(r.tail.isEmpty()?"":". "+r.tail));if(interactive)cell.setOnClickPendingIntent(R.id.v2_row,open(c,id,r.route));v.addView(R.id.v2_rows,cell);
        }return v;
    }
}
