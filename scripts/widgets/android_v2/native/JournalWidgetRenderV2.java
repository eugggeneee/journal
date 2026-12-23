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
    /** Choose size using the actual Android shaping engine and available line height. */
    static String fit(Context c,RemoteViews views,int id,String s,float avail,float maxH,int start,int min,boolean title){
        TextPaint p=new TextPaint(1);p.setTypeface(face(c));String result=s;int use=start;
        for(;use>=min;use--){p.setTextSize(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,use,c.getResources().getDisplayMetrics()));StaticLayout l=StaticLayout.Builder.obtain(s,0,s.length(),p,max(1,ui(c,avail))).setIncludePad(false).setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(android.text.Layout.HYPHENATION_FREQUENCY_NONE).build();if(l.getLineCount()<=2&&l.getHeight()<=ui(c,maxH))break;}
        if(use<min){use=min;if(s.length()>0)result=title?"Открыть подробнее":"Открыть запись";}
        views.setTextViewTextSize(id,TypedValue.COMPLEX_UNIT_SP,use);views.setContentDescription(id,s);return result;
    }
    static String[] refreshFeedback(Context c,String day,long now){
        JSONObject state=object(c.getSharedPreferences("journal.widgets.v2.refresh",0).getString(day,""));
        long age=now-state.optLong("at",0);String status=state.optString("status","");
        if(age>=0&&status.equals("loading")&&age<50000)return new String[]{"…","Проверяем расписание"};
        if(age>=0&&age<7000){if(status.equals("updated"))return new String[]{"✓","Расписание обновлено"};if(status.equals("unchanged"))return new String[]{"✓","Расписание не изменилось"};if(status.equals("unavailable")||status.equals("error"))return new String[]{"!","Не удалось обновить расписание"};}
        return new String[]{"↻","Обновить расписание"};
    }
    public static RemoteViews render(Context c,int id,String kind,float width,float height,boolean lock,long now){
        float w=max(48,min(width,1400)),h=max(42,min(height,1600));JSONObject opts=options(c,id);boolean strict=lock||opts.optBoolean("hidePersonal");JSONObject snap=snapshot(c,strict,now);
        JournalWidgetModelV2 m=JournalWidgetModelV2.build(snap,opts,kind,now,strict);float scale=c.getResources().getConfiguration().fontScale;
        boolean small=h<110||w<132,wide=!small&&w>=280&&h<235,panel=!small&&!wide&&(h<250||w<240);String layout=small?"small":wide?"wide":panel?"panel":"tall";
        RemoteViews v=new RemoteViews(c.getPackageName(),res(c,"layout","v2_widget_"+layout));String theme=theme(opts);int[] colors=palette(c,theme);int bg=colors[0],fg=colors[1];float pad=small?8:12;
        v.setInt(android.R.id.background,"setBackgroundResource",style(c,theme,"surface"));v.setViewPadding(R.id.v2_body,ui(c,pad),ui(c,pad),ui(c,pad),ui(c,pad));
        boolean art=!strict&&opts.optBoolean("illustration",true);visible(v,R.id.v2_art,art);
        if(art){int bw=max(1,round(w*min(1f,220f/max(w,h)))),bh=max(1,round(h*min(1f,220f/max(w,h))));Bitmap b=Bitmap.createBitmap(bw,bh,Bitmap.Config.ARGB_8888);Canvas cv=new Canvas(b);JournalWidgetMotif.INSTANCE.draw(cv,0,0,bw,bh,fg);v.setImageViewBitmap(R.id.v2_art,b);}
        v.setOnClickPendingIntent(android.R.id.background,open(c,id,m.route));
        float bodyW=w-2*pad,sw=wide?bodyW*.5f:bodyW;boolean refresh=!small&&!strict&&!m.refreshDay.isEmpty()&&sw>=225&&h>=142;
        String nm=m.number;if(m.unit.equals("≈")&&!nm.isEmpty())nm="≈"+nm;
        String badge=small&&!nm.isEmpty()?nm:!m.badge.isEmpty()?m.badge:kind.equals("week")?"Пн":"•";
        v.setInt(R.id.v2_badge,"setBackgroundResource",style(c,theme,"badge"));text(v,R.id.v2_badge,badge,bg);v.setContentDescription(R.id.v2_badge,null);
        String secondary=(m.unit.equals("≈")?"":m.unit.isEmpty()?"":m.unit+" · ")+m.detail;
        float tw=max(30,sw-(small?56:38)-(refresh?48:0));
        text(v,R.id.v2_title,fit(c,v,R.id.v2_title,m.title,tw,small?h*.54f:48,small?15:16,10,true),fg);
        text(v,R.id.v2_detail,fit(c,v,R.id.v2_detail,secondary,small?tw:sw,small?h*.43f:48,12,10,false),fg);
        if(small)return v;
        text(v,R.id.v2_kicker,m.kicker,fg);text(v,R.id.v2_number,nm,fg);v.setTextViewTextSize(R.id.v2_number,TypedValue.COMPLEX_UNIT_SP,min(wide?48:60, max(20,(sw-15)/max(1,nm.length())*1.35f))/max(1,scale));
        String extra=m.consistency.isEmpty()?m.stats:m.consistency+(m.stats.isEmpty()?"":" · "+m.stats);
        text(v,R.id.v2_stats,(!panel&&!wide&&h>=310)?extra:"",fg);
        boolean rail=m.rail&&sw>=117&&h>=(wide?175:205)*min(1.7f,scale);visible(v,R.id.v2_rail,rail);
        if(rail){List<JournalDayRailV2.Part> parts=JournalDayRailV2.geometry(m.slots,now,sw);boolean full=!wide&&!panel;
            if(parts.isEmpty())visible(v,R.id.v2_rail,false);else{
                int[] railTone=theme.equals("dark")?new int[]{0xff374379,0xffdde1ff,0xff5c3d56,0xffffd7f3}:theme.equals("light")?new int[]{0xffccd4f6,0xff374379,0xffffd7f3,0xff5c3d56}:colors;
                float d=max(1,min(2,c.getResources().getDisplayMetrics().density));v.setImageViewBitmap(R.id.v2_rail_art,JournalDayRailV2.paint(parts,sw,38,d,now,railTone[0],railTone[1],railTone[2],railTone[3],full));
                StringBuilder desc=new StringBuilder("Ход дня");v.removeAllViews(R.id.v2_rail_labels);for(JournalDayRailV2.Part p:parts){
                    RemoteViews lab=new RemoteViews(c.getPackageName(),R.layout.v2_rail_label);lab.setTextColor(R.id.v2_rail_label,railTone[1]);
                    int n=ui(c,p.x+p.width+p.gap)-ui(c,p.x);lab.setInt(R.id.v2_rail_label,"setWidth",n);lab.setViewPadding(R.id.v2_rail_label,0,0,ui(c,p.gap),0);
                    lab.setTextViewText(R.id.v2_rail_label,p.pause()?"":""+p.number);lab.setTextViewTextSize(R.id.v2_rail_label,TypedValue.COMPLEX_UNIT_SP,min(14,p.width*.7f)/max(1,scale));v.addView(R.id.v2_rail_labels,lab);
                    if(!p.pause())desc.append(", ").append(p.number).append(" пара").append(p.active?", сейчас":"");
                }v.setContentDescription(R.id.v2_rail,desc.toString());
            }}
        visible(v,R.id.v2_refresh,refresh);if(refresh){String[] feedback=refreshFeedback(c,m.refreshDay,now);v.setTextViewText(R.id.v2_refresh,feedback[0]);v.setTextColor(R.id.v2_refresh,fg);v.setOnClickPendingIntent(R.id.v2_refresh,JournalWidgetV2Provider.refresh(c,id,m.refreshDay));v.setContentDescription(R.id.v2_refresh,feedback[1]+": "+JournalWidgetModelV2.caption(m.refreshDay));}
        int used=wide?0:145+(rail?38:0)+(extra.isEmpty()?0:22);float rowH=(h-24-used);
        int limit=wide?min(4,(int)(h-22)/(int)max(32,32*scale)):min(8,max(0,(int)(rowH/max(33,34*scale))));
        if(kind.equals("actions")&&limit<3&&!small){
            // Preserve all three independent actions even when the primary counter will not fit.
            visible(v,R.id.v2_number,false);visible(v,R.id.v2_detail,false);limit=3;
        }
        v.removeAllViews(R.id.v2_rows);int count=min(limit,m.rows.size());visible(v,R.id.v2_rows,count>0);
        float rw=wide?bodyW*.5f-8:bodyW;
        for(int i=0;i<count;i++){JournalWidgetModelV2.Row r=m.rows.get(i);
            RemoteViews cell=new RemoteViews(c.getPackageName(),R.layout.v2_widget_row);int ink=r.selected?bg:fg;
            cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,r.selected?"sel":"row"));text(cell,R.id.v2_lead,r.lead,ink);
            boolean tail=rw>195&&!r.tail.isEmpty();text(cell,R.id.v2_tail,tail?r.tail:"",ink);float avail=rw-15-min(58,r.lead.length()*8)-(tail?min(60,r.tail.length()*7):0);
            text(cell,R.id.v2_row_title,fit(c,cell,R.id.v2_row_title,r.text,max(38,avail),42,13,9,false),ink);cell.setContentDescription(R.id.v2_row,r.lead+". "+r.text+(r.tail.isEmpty()?"":". "+r.tail));cell.setOnClickPendingIntent(R.id.v2_row,open(c,id,r.route));v.addView(R.id.v2_rows,cell);
        }return v;
    }
}
