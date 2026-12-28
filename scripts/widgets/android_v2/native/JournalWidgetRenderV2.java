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
        if(i==7&&Build.VERSION.SDK_INT>=31){
            boolean night=(c.getResources().getConfiguration().uiMode&android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES;
            return night
                ?new int[]{c.getColor(android.R.color.system_accent1_800),c.getColor(android.R.color.system_accent1_100),c.getColor(android.R.color.system_accent3_700),c.getColor(android.R.color.system_accent3_200)}
                :new int[]{c.getColor(android.R.color.system_accent1_100),c.getColor(android.R.color.system_accent1_900),c.getColor(android.R.color.system_accent3_200),c.getColor(android.R.color.system_accent3_800)};
        }
        int b=Color.parseColor("#"+BG[i]),f=Color.parseColor("#"+FG[i]);return new int[]{b,f,i==1?0xffffd8e6:0xff633752,i==1?0xff542735:0xffffd9e8};
    }
    static void text(RemoteViews v,int id,String value,int color){v.setTextViewText(id,value);v.setTextColor(id,color);visible(v,id,!value.isEmpty());}
    /** Follow the host's Android type system. The app brand face is digits only. */
    private static final Typeface BODY=Typeface.create("sans-serif",Typeface.NORMAL);
    private static final Typeface BODY_BOLD=Typeface.create("sans-serif",Typeface.BOLD);
    private static Typeface timerTypeface;
    static Typeface face(Context c){return BODY;}
    static synchronized Typeface timerFace(Context c){
        if(Build.VERSION.SDK_INT<26)return BODY;
        if(timerTypeface==null)timerTypeface=c.getResources().getFont(R.font.journal_timer);
        return timerTypeface;
    }
    private static float spPx(Context c,float size){return TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,size,c.getResources().getDisplayMetrics());}
    private static TextPaint paint(Context c,Typeface type,int size){TextPaint p=new TextPaint(1);p.setTypeface(type);p.setTextSize(spPx(c,size));return p;}
    private static float textWidthDp(Context c,String s,int size){return paint(c,BODY,size).measureText(s)/c.getResources().getDisplayMetrics().density;}
    // One-line display digits must fit their *actual* brand glyph metrics, not
    // an average character width or a manually divided accessibility fontScale.
    private static float timerWidth(Context c,String s,int size){
        TextPaint p=paint(c,timerFace(c),size);Rect ink=new Rect();p.getTextBounds(s,0,s.length(),ink);
        return (max(p.measureText(s),ink.right)-min(0,ink.left))/c.getResources().getDisplayMetrics().density+3;
    }
    private static Measured measuredTimer(Context c,String digits,float width,float budget,int start,int floor){
        if(digits.isEmpty())return null;
        float den=c.getResources().getDisplayMetrics().density;
        for(int size=start;size>=floor;size--){
            if(timerWidth(c,digits,size)>width)continue;
            TextPaint p=paint(c,timerFace(c),size);
            StaticLayout reading=StaticLayout.Builder.obtain(digits,0,digits.length(),p,max(1,ui(c,width-1)))
                .setIncludePad(false).setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE).build();
            float h=reading.getHeight()/den+3;
            if(reading.getLineCount()==1&&h<=budget)return new Measured(digits,size,h);
        }
        return null;
    }
    /** Measure actual font metrics and reject a wrapping boundary inside a word. */
    private static int height(Context c,String s,float avail,int size,boolean bold,int lines){
        if(s.isEmpty())return 0;TextPaint p=new TextPaint(1);p.setTypeface(bold?BODY_BOLD:BODY);p.setTextSize(spPx(c,size));
        StaticLayout l=StaticLayout.Builder.obtain(s,0,s.length(),p,max(1,ui(c,avail))).setIncludePad(false)
            .setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(android.text.Layout.HYPHENATION_FREQUENCY_NONE).build();
        if(l.getLineCount()>lines)return Integer.MAX_VALUE;
        for(int i=0;i<l.getLineCount();i++)if(l.getLineMax(i)>ui(c,avail)+1)return Integer.MAX_VALUE;
        for(int i=0;i<l.getLineCount()-1;i++){int end=l.getLineEnd(i);if(end>0&&end<s.length()&&Character.isLetterOrDigit(s.charAt(end-1))&&Character.isLetterOrDigit(s.charAt(end)))return Integer.MAX_VALUE;}
        return l.getHeight();
    }
    private static int fittedSize(Context c,String s,float avail,float maxH,int start,int min,boolean bold){
        if(s.isEmpty())return start;int h=ui(c,maxH);
        for(int lines=1;lines<=2;lines++){for(int sz=start;sz>=(lines==1?max(min,start-3):min);sz--){
            if(height(c,s,avail,sz,bold,lines)<=h)return sz;
        }}return -1;
    }
    /** If the whole real label cannot fit, keep complete meaningful words and full accessibility text.
     * A native layout must never be given an unmeasured generic fallback or a clipped source string. */
    static String fit(Context c,RemoteViews views,int id,String s,float avail,float maxH,int start,int min,boolean title){
        int size=fittedSize(c,s,avail,maxH,start,min,title);String label=s;
        if(size<0){label="";int n=s.length();
            // The maximum projection label is bounded by the snapshot contract. Try whole-word prefixes first.
            for(int i=n-1;i>0;i--)if(Character.isWhitespace(s.charAt(i))||s.charAt(i)=='/'||s.charAt(i)==','||s.charAt(i)==';'){
                String part=s.substring(0,i).trim();if(part.isEmpty())continue;String candidate=part+"…";
                int found=fittedSize(c,candidate,avail,maxH,max(min,start-2),min,title);if(found>=0){label=candidate;size=found;break;}
            }
            // One exceptionally long word still has a useful recognizable prefix, never an unlabeled action.
            if(size<0)for(int i=n-1;i>0;i--){if(Character.isHighSurrogate(s.charAt(i-1)))continue;String candidate=s.substring(0,i).trim()+"…";
                int found=fittedSize(c,candidate,avail,maxH,max(min,start-2),min,title);if(found>=0){label=candidate;size=found;break;}}
        }
        views.setTextViewTextSize(id,TypedValue.COMPLEX_UNIT_SP,size<0?min:size);views.setContentDescription(id,s);return label;
    }
    /** Native measured width and height, with a rounding margin. */
    private static final class Measured {
        final String text;final int sp;final float dp;
        Measured(String text,int sp,float dp){this.text=text;this.sp=sp;this.dp=dp;}
    }
    private static Measured measured(Context c,String[] candidates,float width,float budget,int start,int floor,boolean bold,int lines){
        float den=c.getResources().getDisplayMetrics().density;
        for(String candidate:candidates){if(candidate==null||candidate.isEmpty())continue;
            for(int sz=start;sz>=floor;sz--){int pixels=height(c,candidate,max(1,width-3),sz,bold,lines);
                if(pixels!=Integer.MAX_VALUE&&pixels/den+3<=budget)return new Measured(candidate,sz,pixels/den+3);}}
        return null;
    }
    private static Measured measuredShort(Context c,String raw,float width,float budget,int start,int floor,boolean bold,int lines){
        Measured result=measured(c,new String[]{raw},width,budget,start,floor,bold,lines);if(result!=null)return result;
        for(int i=raw.length()-1;i>0;i--)if(Character.isWhitespace(raw.charAt(i))){String part=raw.substring(0,i).trim();
            result=measured(c,new String[]{part+"…"},width,budget,start,floor,bold,lines);if(result!=null)return result;}
        return null;
    }
    private static void place(RemoteViews v,int id,Measured value,int color,String description){
        if(value==null){visible(v,id,false);return;}
        v.setTextViewTextSize(id,TypedValue.COMPLEX_UNIT_SP,value.sp);text(v,id,value.text,color);v.setContentDescription(id,description);
    }
    private static String statusLabel(String kind,JournalWidgetModelV2 m){
        if(m.consistency.isEmpty())return m.kicker;
        return kind.equals("schedule")?m.kicker+" · "+m.consistency:m.consistency;
    }
    private static String roomStatus(String kind,JournalWidgetModelV2 m){
        int marker=m.kicker.indexOf(" · ауд. ");
        return kind.equals("now")&&marker>=0&&!m.consistency.isEmpty()?m.kicker.substring(marker+3)+" · "+m.consistency:"";
    }
    private static String compactDateStatus(String kind,JournalWidgetModelV2 m,boolean twoLines){
        if(!kind.equals("schedule")||m.consistency.isEmpty()||!m.route.startsWith("schedule/"))return statusLabel(kind,m);
        String date=m.route.substring("schedule/".length());
        if(!routeDate(date))return statusLabel(kind,m);
        return date.substring(8)+"."+date.substring(5,7)+(twoLines?"\n":" · ")+m.consistency;
    }
    private static Measured measuredStatus(Context c,String kind,JournalWidgetModelV2 m,float width,float budget,int start){
        String full=statusLabel(kind,m);
        Measured result=measured(c,new String[]{roomStatus(kind,m),full,compactDateStatus(kind,m,false)},width,budget,start,10,false,1);
        // Prefer a complete one-line short date over unnecessary wrapping.
        if(result==null&&kind.equals("schedule")&&!m.consistency.isEmpty())
            result=measured(c,new String[]{compactDateStatus(kind,m,true)},width,budget,start,10,false,2);
        return result;
    }
    private static String visibleLead(String kind,JournalWidgetModelV2.Row row){
        boolean requiredTail=kind.equals("grades")&&row.tail.equals("ОКР")
                ||kind.equals("absences")&&row.text.equals("Остаток лимита")&&!row.tail.isEmpty();
        return requiredTail?row.lead+"\n"+row.tail:row.lead;
    }
    private static String visibleTail(String kind,JournalWidgetModelV2.Row row){
        return visibleLead(kind,row).equals(row.lead)?row.tail:"";
    }
    private static String compactReading(String kind,JournalWidgetModelV2 m,String number){
        if(kind.equals("week")&&m.scaleValue>=0&&m.scaleValue<1&&!number.isEmpty())return metric(m,number)+" · "+Math.round(m.scaleValue*7)+"/7";
        if(number.isEmpty())return m.title;
        return metric(m,number);
    }
    private static String shortKicker(String label){
        if(label.contains("Из кэша"))return "Из кэша";
        if(label.equals("Средний балл снизился"))return "Балл снизился";
        if(label.equals("Средний балл растёт"))return "Балл растёт";
        if(label.equals("Ниже цели по предмету"))return "Ниже цели";
        if(label.equals("Неуважительные пропуски"))return "Без уваж. причины";
        return label;
    }
    private static String shortTitle(String title){
        if(title.equals("Пока нет опубликованных дней"))return "Дни не опубликованы";
        if(title.equals("Без неуважительных пропусков"))return "Нет неуваж. пропусков";
        if(title.equals("Данные за прошлый месяц"))return "Прошлый месяц";
        if(title.equals("Расписание не опубликовано"))return "Не опубликовано";
        if(title.equals("Пропуски без уваж. причины"))return "Неуваж. пропуски";
        return title;
    }
    private static String metric(JournalWidgetModelV2 m,String number){return number+(m.unit.isEmpty()||m.unit.equals("≈")?"":" "+m.unit);}
    private static String succinct(String kind,JournalWidgetModelV2 m,String number){
        if(kind.equals("actions"))return "Действия";
        if(number.isEmpty())return m.title;
        switch(kind){
            case "now":return metric(m,number)+" "+m.detail.split(" · ",2)[0];
            case "schedule":return metric(m,number);
            case "tasks":return metric(m,number);
            case "grades":return "Балл "+number;
            case "absences":return "Пропуски: "+number+" ч";
            case "week":return metric(m,number)+(m.scaleValue>=0&&m.scaleValue<1?" · "+Math.round(m.scaleValue*7)+"/7 дней":"");
            case "actions":return "Действия";
            default:return m.title;
        }
    }
    private static String shortDetail(String kind,JournalWidgetModelV2 m){
        if(kind.equals("week")&&m.scaleValue>=0&&m.scaleValue<1)return "Опубликовано: "+Math.round(m.scaleValue*7)+"/7";
        if(kind.equals("absences"))return m.detail.replace(" лимита","");
        return m.detail;
    }
    private static float leadWidth(Context c,String value){float width=0;for(String line:value.split("\n"))width=max(width,textWidthDp(c,line,12));return width;}
    private static String symbol(String k){switch(k){case "tasks":return "✓";case "grades":return "★";case "absences":return "◷";case "schedule":return "▦";case "actions":return "+";case "week":return "Пн";default:return "◷";}}
    /** A scalar grade/absence/task ratio, deliberately distinct from the DayBar. */
    private static Bitmap measureBar(Context c,float width,double fraction,int bg,int fg,float factor){
        float den=max(1f,min(2f,c.getResources().getDisplayMetrics().density))*factor;int w=max(1,round(width*den)),h=max(1,round(9*den));Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);Canvas cv=new Canvas(b);Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);float center=h*.5f,r=1.6f*den,top=center-r,bottom=center+r;
        p.setColor(fg);p.setAlpha(78);cv.drawRoundRect(0,top,w,bottom,r,r,p);float v=(float)Math.max(0,Math.min(1,fraction));if(v>0){p.setAlpha(255);cv.drawRoundRect(0,top,Math.max(1,w*v),bottom,r,r,p);}return b;
    }
    static String[] refreshFeedback(Context c,String day,long now){
        JSONObject state=refreshState(c,day);
        long age=now-state.optLong("at",0);String status=state.optString("status","");
        if(age>=0&&status.equals("loading")&&age<50000)return new String[]{"loading","Проверяем расписание"};
        if(age>=0&&age<7000){if(status.equals("updated"))return new String[]{"success","Расписание обновлено"};if(status.equals("unchanged"))return new String[]{"success","Расписание не изменилось"};if(status.equals("unavailable")||status.equals("error"))return new String[]{"error","Не удалось обновить расписание"};}
        return new String[]{"ready","Обновить расписание"};
    }
    /** The only refresh target: fixed vector geometry and truthful spoken feedback.
     * Preview draws the same control but never binds an action. */
    private static void refreshControl(Context c,RemoteViews v,int id,String theme,String day,long now,boolean show,boolean interactive){
        visible(v,R.id.v2_refresh,show);if(!show)return;
        String[] feedback=refreshFeedback(c,day,now);
        v.setImageViewResource(R.id.v2_refresh,style(c,theme,"refresh_"+feedback[0]));
        v.setContentDescription(R.id.v2_refresh,feedback[1]+": "+JournalWidgetModelV2.caption(day));
        if(interactive)v.setOnClickPendingIntent(R.id.v2_refresh,JournalWidgetV2Provider.refresh(c,id,day));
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
    private static void renderRail(Context c,RemoteViews v,JournalWidgetModelV2 m,long now,float sw,float density,float factor,String theme,int[] colors,boolean full){
        float scale=c.getResources().getConfiguration().fontScale;
        {List<JournalDayRailV2.Part> parts=JournalDayRailV2.geometry(m.slots,now,sw);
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
    }
    private static final class ShortTimer {
        final Measured digits,unit,status,title,detail;
        ShortTimer(Measured digits,Measured unit,Measured status,Measured title,Measured detail){
            this.digits=digits;this.unit=unit;this.status=status;this.title=title;this.detail=detail;
        }
    }
    private static ShortTimer shortTimer(Context c,JournalWidgetModelV2 m,float width,float available){
        if(!m.timed||m.number.isEmpty())return null;
        // The narrowest supported home/keyguard hosts keep an intact numeric
        // reading, the unit and (when relevant) the cache marker at 200%.
        // Remove optional prose before reducing the primary display.
        float budget=max(1,available-3);
        int start=width>=275?40:32;
        String reason=m.detail.split(" · ",2)[0];
        for(int size=start;size>=12;size--){
            Measured digits=measuredTimer(c,m.number,width,budget,size,size);
            if(digits==null)continue;
            float facts=width-timerWidth(c,m.number,size)-8;
            Measured unit=measured(c,new String[]{m.unit},facts,budget,14,10,false,1);
            if(unit==null)continue;
            float left=budget-unit.dp;
            Measured status=null;
            if(!m.consistency.isEmpty()){
                status=measured(c,new String[]{roomStatus("now",m),m.consistency},facts,left,12,10,false,1);
                if(status==null)continue;
                left-=status.dp;
            }
            Measured detail=measured(c,new String[]{m.detail,reason},facts,left,12,10,false,2);
            if(detail!=null)left-=detail.dp;
            Measured title=measuredShort(c,m.title,facts,left,14,11,true,2);
            return new ShortTimer(digits,unit,status,title,detail);
        }
        // Launchers can resize as far as the declared 108×44dp minimum,
        // substantially smaller than the normal 2×1 family. At extreme
        // text scale the truthful spoken unit/freshness must remain available,
        // even if their visible labels cannot physically co-exist with digits.
        // Never replace the display face with a bitmap or a generic sentence.
        if(width<164||available<80){
            for(int size=start;size>=8;size--){
                Measured digits=measuredTimer(c,m.number,width,max(1,available-1),size,size);
                if(digits==null)continue;
                float facts=width-timerWidth(c,m.number,size)-8;
                Measured unit=measured(c,new String[]{m.unit},facts,budget,11,9,false,1);
                if(unit!=null)return new ShortTimer(digits,unit,null,null,null);
            }
            Measured digits=measuredTimer(c,m.number,width,max(1,available-1),start,8);
            if(digits!=null)return new ShortTimer(digits,null,null,null,null);
        }
        return null;
    }
    private static void renderShortTimer(RemoteViews v,JournalWidgetModelV2 m,ShortTimer plan,int fg){
        place(v,R.id.v2_countdown,plan.digits,fg,plan.unit==null?metric(m,m.number):m.number);
        place(v,R.id.v2_unit,plan.unit,fg,m.unit);
        place(v,R.id.v2_kicker,plan.status,fg,m.kicker+(m.consistency.isEmpty()?"":" · "+m.consistency));
        place(v,R.id.v2_title,plan.title,fg,m.title);
        place(v,R.id.v2_detail,plan.detail,fg,m.detail);
        v.setContentDescription(android.R.id.background,m.title+". "+metric(m,m.number)+". "+m.detail+
            (m.kicker.isEmpty()?"":". "+m.kicker)+(m.consistency.isEmpty()?"":". "+m.consistency));
    }
    private static boolean lessonList(String kind){return kind.equals("schedule")||kind.equals("now");}
    /** Reserve separately rounded physical pixels, not nominal dp. A 36dp
     * row plus margin can round up four times on a 180dp host. */
    static int lessonCapacityPixels(int pane,int footer,int summary,int top,int row,int gap,boolean wide){
        if(pane<=0||row<=0||gap<0)return 0;
        int available=pane-Math.max(0,footer)-(wide?0:Math.max(0,summary)+Math.max(0,top))-2;
        return Math.max(0,Math.min(4,available/(row+gap)));
    }
    private static int actualLines(Context c,String label,float width,int size,boolean bold,int lines){
        if(label.isEmpty())return 0;
        int exact=height(c,label,max(1,width),size,bold,lines);
        if(exact!=Integer.MAX_VALUE)return exact;
        // A conservative native line box for an expanded/wrapped label.
        Paint.FontMetricsInt fm=paint(c,bold?BODY_BOLD:BODY,size).getFontMetricsInt();
        return max(1,fm.descent-fm.ascent)*lines;
    }
    private static int fittedLines(Context c,String label,float width,float height,int start,int floor,boolean bold){
        if(label.isEmpty())return 0;
        int sp=fittedSize(c,label,width,height,start,floor,bold);
        return actualLines(c,label,width,sp<0?floor:sp,bold,2);
    }
    private static int displayLine(Context c,String number,int size,boolean timer){
        if(number.isEmpty())return 0;
        TextPaint p=paint(c,timer?timerFace(c):BODY_BOLD,size);
        int width=max(1,(int)Math.ceil(p.measureText(number))+ui(c,4));
        return StaticLayout.Builder.obtain(number,0,number.length(),p,width)
            .setIncludePad(false).setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE).build().getHeight()+1;
    }
    private static int lessonFooter(Context c,JournalWidgetModelV2 m,float bodyWidth,boolean tiles,boolean stats){
        if(!tiles)return stats?actualLines(c,m.stats,bodyWidth,11,false,2):0;
        float tileWidth=max(1,(bodyWidth-6)/3-12);
        String[] labels={"Средний балл","Пропуски","Задания"};
        int highest=0;
        for(int i=0;i<3;i++)if(!m.metricValues[i].isEmpty())
            highest=max(highest,ui(c,10)+actualLines(c,labels[i],tileWidth,10,false,2)+
                actualLines(c,m.metricValues[i],tileWidth,14,true,1));
        return ui(c,5)+highest;
    }

    private static boolean lessonRow(JournalWidgetModelV2.Row row){return row.route.startsWith("schedule/");}
    private static String scheduleSpeech(JournalWidgetModelV2 m){
        String speech=m.title+". "+metric(m,m.number)+". "+m.detail+
            (m.kicker.isEmpty()?"":". "+m.kicker)+(m.consistency.isEmpty()?"":". "+m.consistency);
        for(JournalWidgetModelV2.Row row:m.rows)if(row.route.startsWith("changes/"))
            speech+=". "+row.text+(row.tail.isEmpty()?"":": "+row.tail);
        return speech;
    }
    private static final class SquareCell {
        final JournalWidgetModelV2.Row row;final Measured lead,title;
        SquareCell(JournalWidgetModelV2.Row row,Measured lead,Measured title){this.row=row;this.lead=lead;this.title=title;}
    }
    private static Measured squareLabel(Context c,String raw,float width,float height){
        Measured result=measuredShort(c,raw,width,height,13,10,false,2);
        // Long, single-word names need their recognizable prefix, not a
        // blank row. Full original text remains available to TalkBack.
        if(result==null)for(int i=raw.length()-1;i>0;i--){
            if(Character.isHighSurrogate(raw.charAt(i-1)))continue;
            result=measured(c,new String[]{raw.substring(0,i).trim()+"…"},width,height,12,10,false,2);
            if(result!=null)break;
        }
        return result;
    }
    private static List<SquareCell> squareCells(Context c,List<JournalWidgetModelV2.Row> actual,float width,float budget){
        for(int count=min(4,actual.size());count>=1;count--){
            // Give each genuine lesson an equal, measured height. A 28dp
            // visual row and 2dp gap admit four on the standard 180dp square;
            // the entire widget also provides the full schedule tap target.
            float per=min(42,(budget-2*count)/count);
            if(per<28)continue;
            ArrayList<SquareCell> cells=new ArrayList<>();
            for(int j=0;j<count;j++){
                JournalWidgetModelV2.Row row=actual.get(j);
                Measured lead=measured(c,new String[]{row.lead},width*.38f,per-4,11,10,false,1);
                if(lead==null&&!row.lead.isEmpty())break;
                float leadW=lead==null?0:textWidthDp(c,lead.text,lead.sp)+7;
                Measured title=squareLabel(c,row.text,max(1,width-12-leadW),per-4);
                if(title==null)break;
                float used=max(28,max(title.dp,lead==null?0:lead.dp)+4);
                if(used>per+1)break;
                cells.add(new SquareCell(row,lead,title));
            }
            if(cells.size()==count)return cells;
        }
        return Collections.emptyList();
    }
    private static void renderSquareSchedule(Context c,RemoteViews v,JournalWidgetModelV2 m,
            List<JournalWidgetModelV2.Row> rows,float width,float available,String theme,int[] colors){
        int bg=colors[0],fg=colors[1];float budget=max(1,available-3);
        v.setContentDescription(android.R.id.background,scheduleSpeech(m));
        Measured status=measuredStatus(c,"schedule",m,width,min(48,budget),12);
        // Date/freshness is mandatory. A short exact date is preferred to an
        // ellipsized or missing cache marker.
        if(status==null)status=measured(c,new String[]{compactDateStatus("schedule",m,true),statusLabel("schedule",m)},width,budget,11,10,false,2);
        place(v,R.id.v2_kicker,status,fg,statusLabel("schedule",m));
        if(status!=null)budget-=status.dp;
        ArrayList<JournalWidgetModelV2.Row> actual=new ArrayList<>();
        for(JournalWidgetModelV2.Row row:rows)if(lessonRow(row))actual.add(row);
        List<SquareCell> cells=squareCells(c,actual,width,budget);
        v.removeAllViews(R.id.v2_rows);visible(v,R.id.v2_rows,!cells.isEmpty());
        if(cells.isEmpty()){
            // An extreme resize/text scale can legitimately leave no complete
            // lesson row. Keep the actual count rather than a blank card.
            Measured fallback=measured(c,new String[]{metric(m,m.number),m.title},width,budget,16,10,true,2);
            place(v,R.id.v2_title,fallback,fg,metric(m,m.number));return;
        }
        for(SquareCell item:cells){
            JournalWidgetModelV2.Row row=item.row;int ink=row.selected?bg:fg;
            RemoteViews cell=new RemoteViews(c.getPackageName(),R.layout.v2_widget_square_row);
            place(cell,R.id.v2_lead,item.lead,ink,row.lead);
            place(cell,R.id.v2_row_title,item.title,ink,row.text);
            cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,row.selected?"sel":"row"));
            cell.setContentDescription(R.id.v2_row,row.lead+". "+row.text+(row.tail.isEmpty()?"":". "+row.tail));
            // Compact rows lead to the same full schedule route. The entire
            // tile remains the correctly sized native click region.
            v.addView(R.id.v2_rows,cell);
        }
    }
    private static void renderAccessible(Context c,RemoteViews v,int id,String kind,JournalWidgetModelV2 m,List<JournalWidgetModelV2.Row> rows,float width,float available,String theme,int[] colors,boolean strict,boolean interactive,long now,float density,float factor){
        int bg=colors[0],fg=colors[1];float budget=max(1,available-4);
        String number=m.number;if(m.unit.equals("≈")&&!number.isEmpty())number="≈"+number;
        String hint=shortDetail(kind,m), title=m.title;
        if(kind.equals("absences")&&!number.isEmpty())title="Пропуски без уваж. причины";
        String status=statusLabel(kind,m);
        v.setContentDescription(android.R.id.background,kind.equals("schedule")?scheduleSpeech(m):m.title+". "+metric(m,number)+". "+m.detail+(m.kicker.isEmpty()?"":". "+m.kicker)+(m.consistency.isEmpty()?"":". "+m.consistency));
        if(kind.equals("actions")){
            // Fixed independent 48dp touch targets, including protected surfaces.
            v.removeAllViews(R.id.v2_rows);visible(v,R.id.v2_rows,true);
            if(!m.consistency.isEmpty()&&available>=190)place(v,R.id.v2_kicker,measured(c,new String[]{m.consistency},width,min(36,available-153),12,11,false,1),fg,m.consistency);
            for(JournalWidgetModelV2.Row row:rows){RemoteViews cell=new RemoteViews(c.getPackageName(),R.layout.v2_widget_accessible_action);
                Measured label=measured(c,new String[]{row.text},width-14,39,16,11,false,1);
                if(label==null)label=measured(c,new String[]{row.lead},width-14,39,14,10,false,1);
                place(cell,R.id.v2_row_title,label,fg,row.text);cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,"row"));
                cell.setContentDescription(R.id.v2_row,row.text);if(interactive)cell.setOnClickPendingIntent(R.id.v2_row,open(c,id,row.route));v.addView(R.id.v2_rows,cell);}
            return;
        }
        // Reserve freshness and the actual primary reading first. No empty
        // placeholders consume space; maximum-font detail is then progressive.
        Measured statusValue=null;
        if(!m.consistency.isEmpty()){
            statusValue=measuredStatus(c,kind,m,width,min(60,budget),13);
            if(statusValue!=null)budget-=statusValue.dp;
        }
        Measured value=null,unit=null;float metricH=0;
        String unitText=m.unit.equals("≈")?"":m.unit;
        if(!number.isEmpty()){
            unit=measured(c,new String[]{unitText},max(1,width*.46f),budget*.4f,14,11,false,1);
            float unitWidth=unit==null?0:textWidthDp(c,unit.text,unit.sp)+8;
            if(m.timed&&unit!=null){
                // If the brand reading needs more space, shrink only the unit
                // within its label role first, keeping it an independent TextView.
                value=measuredTimer(c,number,max(1,width-unitWidth),min(budget*.68f,110),38,12);
                if(value==null){
                    unit=measured(c,new String[]{unitText},max(1,width*.46f),budget*.4f,11,10,false,1);
                    unitWidth=unit==null?0:textWidthDp(c,unit.text,unit.sp)+8;
                    if(unit!=null)value=measuredTimer(c,number,max(1,width-unitWidth),budget,32,10);
                }
            }else if(!m.timed&&(unit!=null||unitText.isEmpty()))
                value=measured(c,new String[]{number},max(1,width-unitWidth),min(budget*.53f,100),30,14,true,1);
            if(value==null){
                // Physically smaller than a supported host: keep truthful content
                // and accessible text rather than clipping or presenting fake data.
                unit=null;value=measured(c,new String[]{metric(m,number)},width,budget*.62f,24,10,true,1);
            }
            if(value!=null){metricH=max(value.dp,unit==null?0:unit.dp);budget-=metricH;visible(v,R.id.v2_metric,true);
                int valueId=m.timed&&value.text.equals(number)&&unit!=null?R.id.v2_countdown:R.id.v2_number;
                place(v,valueId,value,fg,valueId==R.id.v2_countdown?number:metric(m,number));place(v,R.id.v2_unit,unit,fg,unitText);
            }
        }

        boolean essentialHint=(kind.equals("now")&&value!=null)||kind.equals("week");Measured hintValue=null;
        if(essentialHint){hintValue=measured(c,new String[]{hint,m.detail.split(" · ",2)[0]},width,min(budget,70),13,11,false,2);if(hintValue!=null)budget-=hintValue.dp;}
        Measured titleValue=measured(c,new String[]{title,shortTitle(title)},width,min(budget,value==null?budget:70),15,11,true,2);
        if(titleValue==null)titleValue=measuredShort(c,title,width,min(budget,70),14,11,true,2);
        if(titleValue==null&&value==null&&hintValue==null){for(int i=title.length()-1;i>0;i--){if(Character.isHighSurrogate(title.charAt(i-1)))continue;titleValue=measured(c,new String[]{title.substring(0,i).trim()+"…"},width,budget,14,11,true,2);if(titleValue!=null)break;}}
        if(titleValue!=null){budget-=titleValue.dp;place(v,R.id.v2_title,titleValue,fg,m.title);}
        if(!essentialHint){hintValue=measured(c,new String[]{hint,m.detail.split(" · ",2)[0]},width,min(budget,70),13,11,false,2);if(hintValue!=null)budget-=hintValue.dp;}
        if(hintValue!=null)place(v,R.id.v2_detail,hintValue,fg,m.detail);
        if(statusValue==null&&m.consistency.isEmpty()){
            statusValue=measured(c,new String[]{status,shortKicker(status)},width,min(budget,40),12,11,false,1);
            if(statusValue!=null&&statusValue.text.equals(title))statusValue=null;
            if(statusValue!=null)budget-=statusValue.dp;
        }
        place(v,R.id.v2_kicker,statusValue,fg,m.kicker+(m.consistency.isEmpty()?"":" · "+m.consistency));
        // Refresh remains a real independent 48dp target wherever the measured
        // remaining geometry allows it, without displacing primary data or freshness.
        if(!strict&&!m.refreshDay.isEmpty()&&width>=117&&budget>=50){
            refreshControl(c,v,id,theme,m.refreshDay,now,true,interactive);budget-=50;
        }
        if(m.rail&&width>=117&&available>=220&&budget>=40){visible(v,R.id.v2_rail,true);renderRail(c,v,m,now,width,density,factor,theme,colors,true);budget-=40;}
        v.removeAllViews(R.id.v2_rows);int count=0;
        int rowCap=lessonList(kind)?4:7;
        for(JournalWidgetModelV2.Row row:rows){
            if(count>=rowCap||budget<35)break;String lead=visibleLead(kind,row);String first=lead.isEmpty()?row.text:lead.replace("\n"," · ")+" · "+row.text;
            Measured label=measuredShort(c,first,width-14,budget-11,13,11,false,2);if(label==null)break;
            RemoteViews cell=new RemoteViews(c.getPackageName(),R.layout.v2_widget_accessible_row);int ink=row.selected?bg:fg;
            String tail=visibleTail(kind,row),speech=first+(tail.isEmpty()?"":". "+tail);
            place(cell,R.id.v2_row_title,label,ink,speech);cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,row.selected?"sel":"row"));
            cell.setContentDescription(R.id.v2_row,speech);if(interactive)cell.setOnClickPendingIntent(R.id.v2_row,open(c,id,row.route));v.addView(R.id.v2_rows,cell);
            count++;budget-=label.dp+11;
        }
        visible(v,R.id.v2_rows,count>0);
    }
    private static RemoteViews compose(Context c,int id,String kind,float width,float height,boolean lock,long now,JSONObject opts,boolean interactive,long bitmapBudget){
        float w=max(48,min(width,1400)),h=max(42,min(height,1600));boolean strict=lock||opts.optBoolean("hidePersonal");JSONObject snap=snapshot(c,strict,now);
        JournalWidgetModelV2 m=JournalWidgetModelV2.build(snap,opts,kind,now,strict);float scale=c.getResources().getConfiguration().fontScale;
        boolean isAction=kind.equals("actions"),shortActions=isAction&&w>=168&&h>=66&&h<180;
        // Arbitrary resize bounds may be smaller than the declared gallery families.
        boolean small=h<110||w<132||(m.timed&&w<180&&h<=180)||(isAction&&h<180&&!shortActions);
        // Vertical compact direct actions would otherwise share 36dp rows
        // underneath a 32dp title. At 2x2 fit three real 48dp buttons first.
        boolean accessible=!small&&(scale>=1.3f||(isAction&&w<280&&h<240));
        boolean wide=!small&&!accessible&&w>=280&&h<235,panel=!small&&!accessible&&!wide&&(h<250||w<240);
        ShortTimer compact=small&&!shortActions?shortTimer(c,m,w-16,h-16):null;
        boolean squareSchedule=!small&&kind.equals("schedule")&&w<245&&h<=225&&m.slots.length()>0;
        String layout=shortActions?"short_actions":compact!=null?"short_timer":small?"small":squareSchedule?"square_schedule":accessible?"accessible":wide?"wide":panel?"panel":"tall";
        RemoteViews v=new RemoteViews(c.getPackageName(),res(c,"layout","v2_widget_"+layout));String theme=theme(opts);int[] colors=palette(c,theme);int bg=colors[0],fg=colors[1];float pad=(small||shortActions)?8:squareSchedule?10:12;
        v.setInt(android.R.id.background,"setBackgroundResource",style(c,theme,"surface"));v.setViewPadding(R.id.v2_body,ui(c,pad),ui(c,pad),ui(c,pad),ui(c,pad));
        String token=motif(opts);
        boolean art=!strict&&!token.equals("solid");visible(v,R.id.v2_art,art);
        // A responsive update shares the display's bitmap byte budget across every member.
        // Only downsample decoration/rail bitmaps when necessary. Text and geometry remain native.
        float motifScale=min(1f,220f/max(w,h)),density=min(2f,max(1f,c.getResources().getDisplayMetrics().density));
        double bound=4*((art?(w*motifScale+1)*(h*motifScale+1):0)+(w*density+1)*(47*density+2));
        float factor=(float)Math.min(1,Math.sqrt(Math.max(1,bitmapBudget*.90)/Math.max(1,bound)));motifScale*=factor;
        if(art){int bw=max(1,round(w*motifScale)),bh=max(1,round(h*motifScale));Bitmap b=Bitmap.createBitmap(bw,bh,Bitmap.Config.ARGB_8888);Canvas cv=new Canvas(b);float radius=c.getResources().getDimension(R.dimen.v2_widget_radius)/c.getResources().getDisplayMetrics().density;Path edge=new Path();edge.addRoundRect(0,0,bw,bh,radius*bw/w,radius*bh/h,Path.Direction.CW);cv.clipPath(edge);if(JournalWidgetMotif.INSTANCE.draw(cv,0,0,bw,bh,fg,bg,token))v.setImageViewBitmap(R.id.v2_art,b);
            else {b.recycle();visible(v,R.id.v2_art,false);}}
        if(interactive)v.setOnClickPendingIntent(android.R.id.background,open(c,id,m.route));
        if(compact!=null){renderShortTimer(v,m,compact,fg);return v;}
        if(shortActions){
            String[] icons={"＋","◷","✎"},labels={"Отметка","Пропуск","Пометка"},routes={"addGrade","addAbsence","addMark"};
            for(int j=0;j<3;j++){int action=res(c,"id","v2_short_action_"+j);float space=(w-2*pad-6)/3f-4;String label=icons[j]+"\n"+labels[j];
                int size=w>=250?fittedSize(c,label,space,40,15,12,true):-1;
                if(size<0){label=icons[j];size=fittedSize(c,label,space,39,20,10,true);}
                v.setTextViewTextSize(action,TypedValue.COMPLEX_UNIT_SP,size<0?12:size);text(v,action,label,fg);v.setInt(action,"setBackgroundResource",style(c,theme,"row"));v.setContentDescription(action,labels[j]);
                if(interactive)v.setOnClickPendingIntent(action,open(c,id,routes[j]));
            }if(!m.consistency.isEmpty())v.setContentDescription(android.R.id.background,"Быстрые действия. "+m.consistency);return v;
        }
        List<JournalWidgetModelV2.Row> rows=new ArrayList<>(m.rows);
        if(kind.equals("now")){JournalWidgetModelV2.Phase ph=JournalWidgetModelV2.phase(obj(obj(snap,"days"),day(now)),now,opts.optBoolean("countBreaks",true));if(ph.valid){java.util.ArrayList<JournalWidgetModelV2.Row> next=new java.util.ArrayList<>();int n=min(rows.size(),m.slots.length());for(int i=0;i<n;i++){JSONObject slot=m.slots.optJSONObject(i);if(slot!=null&&slot.optLong("startMs")>now&&(!ph.before||ph.first==null||slot.optInt("number")!=ph.first.optInt("number")))next.add(rows.get(i));}rows=next;}}
        if(squareSchedule){renderSquareSchedule(c,v,m,rows,w-2*pad,h-2*pad,theme,colors);return v;}
        // Preserve the actual lesson order and prioritize those rows. The
        // optional changes summary stays reachable from the schedule and
        // in spoken widget context; it may follow lessons where space permits.
        if(kind.equals("schedule")){
            rows.sort(Comparator.comparingInt(row->lessonRow(row)?0:1));
            if(!small)v.setContentDescription(android.R.id.background,scheduleSpeech(m));
        }
        if(accessible){renderAccessible(c,v,id,kind,m,rows,w-2*pad,h-2*pad,theme,colors,strict,interactive,now,density,factor);return v;}
        // A wide box becomes one full-width column when all its rows are filtered out.
        // Fit rail bitmap and native labels to the same actual column, not the former half.
        int wideLimit=wide?min(lessonList(kind)?4:3,(int)(h-(isAction?24:22))/(int)(isAction?max(51,48*scale+3):max(39,39*scale))):0;
        boolean split=wide&&!rows.isEmpty()&&(wideLimit>0||kind.equals("actions"));
        float bodyW=w-2*pad,sw=split?bodyW*.5f:bodyW;boolean refresh=!small&&!strict&&!m.refreshDay.isEmpty()&&sw>=225&&h>=142;
        String nm=m.number;if(m.unit.equals("≈")&&!nm.isEmpty())nm="≈"+nm;
        String badge=small&&!nm.isEmpty()?nm:!m.badge.isEmpty()?m.badge:symbol(kind);
        v.setInt(R.id.v2_badge,"setBackgroundResource",style(c,theme,"badge"));text(v,R.id.v2_badge,badge,bg);v.setContentDescription(R.id.v2_badge,null);
        String secondary=(m.unit.equals("≈")?"":m.unit.isEmpty()?"":m.unit+" · ")+m.detail;
        float tw=max(30,sw-(small?56:38)-(refresh?48:0));
        float titleH=small?max(25,h-2*pad):min(90,max(48,h*.27f));int first=small?15:wide?16:18;
        boolean noBadge=!m.title.isEmpty()&&fittedSize(c,m.title,tw,titleH,first,10,true)<0;if(noBadge){visible(v,R.id.v2_badge,false);tw+=small?48:32;}
        String title=fit(c,v,R.id.v2_title,m.title,tw,titleH,first,10,true);text(v,R.id.v2_title,title,fg);
        if(small){
            // The two labels share ONE vertical budget. Never size either independently of its sibling.
            float availH=max(1,h-2*pad-3),availW=max(1,bodyW-56-2);
            String fullSpeech=m.title+". "+metric(m,nm)+". "+m.detail+(m.kicker.isEmpty()?"":". "+m.kicker)+(m.consistency.isEmpty()?"":". "+m.consistency);
            // The average is the primary reading, not fine print inside a
            // 48dp ornamental badge. Reserve its full typography on short
            // tiles, then add a measured context line if it really fits.
            if(kind.equals("grades")&&!nm.isEmpty()){
                float fullWidth=max(1,bodyW-10);
                Measured reading=measured(c,new String[]{nm},fullWidth,availH,22,12,true,1);
                if(reading!=null){
                    visible(v,R.id.v2_badge,false);
                    Measured hint=measured(c,new String[]{m.title+" · "+m.detail,m.title,m.detail},
                        fullWidth,max(0,availH-reading.dp),13,10,false,2);
                    place(v,R.id.v2_title,reading,fg,m.title+": "+nm);
                    place(v,R.id.v2_detail,hint,fg,m.detail);
                    v.setContentDescription(android.R.id.background,fullSpeech);return v;
                }
            }
            String shownTitle=m.title,shownDetail=secondary;
            int titleSize=fittedSize(c,shownTitle,availW,availH,first,10,true);int detailSize=-1;
            if(titleSize>=0){float left=availH-height(c,shownTitle,availW,titleSize,true,2)/c.getResources().getDisplayMetrics().density;
                if(left>1)detailSize=fittedSize(c,shownDetail,availW,left,12,10,false);
                if(detailSize<0){shownDetail=shortDetail(kind,m);if(left>1)detailSize=fittedSize(c,shownDetail,availW,left,12,10,false);}
            }
            if(kind.equals("actions")||titleSize<0||detailSize<0||!m.consistency.isEmpty()){
                // On an extremely short tile, retain the real value/status; remove decoration rather than
                // squeezing a title and subtitle past the bottom pixel of the widget.
                visible(v,R.id.v2_badge,false);availW=max(1,bodyW-10);shownTitle=succinct(kind,m,nm);
                if(kind.equals("actions")&&fittedSize(c,shownTitle,availW,availH,16,10,true)<0)shownTitle="Запись";
                if(!m.consistency.isEmpty()&&!kind.equals("actions")){
                    String combined=shownTitle+"\n"+m.consistency;
                    if(scale<1.3f&&!kind.equals("schedule")&&roomStatus(kind,m).isEmpty()&&!(kind.equals("now")&&availW>=280)
                            &&fittedSize(c,combined,availW,availH,16,10,true)>=0)shownTitle=combined;
                    else {
                    // A marker may not be the last word of truncatable primary copy.
                    // Give it a separate measured native label; trim only optional phase prose.
                    String status=statusLabel(kind,m);
                    Measured marker=measured(c,new String[]{roomStatus(kind,m),status,compactDateStatus(kind,m,false)},availW,availH*.55f,12,10,false,1);
                    Measured value=null;
                    if(marker!=null){
                        if(kind.equals("now")&&availW>=280&&!nm.isEmpty())value=measured(c,new String[]{m.title+" · "+shownTitle,m.title+" · "+metric(m,nm)},availW,availH-marker.dp,16,13,true,2);
                        if(value==null)value=measured(c,new String[]{shownTitle,compactReading(kind,m,nm),nm.isEmpty()?m.title:metric(m,nm)},availW,availH-marker.dp,16,10,true,2);
                    }
                    if(value!=null){
                        place(v,R.id.v2_title,value,fg,m.title+". "+metric(m,nm)+". "+m.detail);
                        place(v,R.id.v2_detail,marker,fg,fullSpeech);v.setContentDescription(android.R.id.background,fullSpeech);return v;
                    }
                    // If the host is physically below any supported family, keep primary
                    // information with full spoken freshness rather than a clipped label.
                    shownTitle=compactReading(kind,m,nm);
                    }
                }
                int compactSize=fittedSize(c,shownTitle,availW,availH,16,10,true);
                float left=compactSize<0?0:availH-height(c,shownTitle,availW,compactSize,true,2)/c.getResources().getDisplayMetrics().density;
                String compactDetail=kind.equals("now")||kind.equals("actions")||!m.consistency.isEmpty()?"":shortDetail(kind,m);
                int compactDetailSize=left>2?fittedSize(c,compactDetail,availW,left,12,10,false):-1;
                String candidate=fit(c,v,R.id.v2_title,shownTitle,availW,availH,16,10,true);
                text(v,R.id.v2_title,candidate,fg);
                if(compactDetailSize>=0){v.setTextViewTextSize(R.id.v2_detail,TypedValue.COMPLEX_UNIT_SP,compactDetailSize);text(v,R.id.v2_detail,compactDetail,fg);}
                else text(v,R.id.v2_detail,"",fg);
            }else{
                visible(v,R.id.v2_badge,true);v.setTextViewTextSize(R.id.v2_title,TypedValue.COMPLEX_UNIT_SP,titleSize);
                v.setTextViewTextSize(R.id.v2_detail,TypedValue.COMPLEX_UNIT_SP,detailSize);
                text(v,R.id.v2_title,shownTitle,fg);text(v,R.id.v2_detail,shownDetail,fg);
                if(nm.length()>=4)v.setTextViewTextSize(R.id.v2_badge,TypedValue.COMPLEX_UNIT_SP,max(10,min(16,54/nm.length()))/max(1,scale));
            }
            v.setContentDescription(android.R.id.background,fullSpeech);return v;
        }
        float numberSize=wide?31:40;
        float displayWidth=0;
        if(m.timed){
            Measured display=measuredTimer(c,nm,max(30,sw-64),min(wide?66:84,h*.45f),wide?43:53,12);
            if(display==null)display=measuredTimer(c,nm,max(30,sw-40),max(40,h*.45f),34,10);
            if(display!=null){numberSize=display.sp;displayWidth=timerWidth(c,nm,display.sp);}
        }else if(!nm.isEmpty()){
            // Ordinary metrics are native, bold system typography, with their
            // actual measured width; do not infer width from character count.
            Measured display=measured(c,new String[]{nm},max(30,sw-66),min(57,h*.36f),wide?31:40,12,true,1);
            numberSize=display==null?12:display.sp;
            displayWidth=paint(c,BODY_BOLD,(int)numberSize).measureText(nm)/c.getResources().getDisplayMetrics().density+3;
        }
        float facts=max(20,sw-displayWidth-20);String unit=m.unit.equals("≈")?"":m.unit;
        text(v,R.id.v2_unit,unit,fg);v.setInt(R.id.v2_unit,"setBackgroundResource",style(c,theme,"row"));
        int unitSp=10;
        if(!unit.isEmpty()){
            int fittedUnit=fittedSize(c,unit,max(10,facts),32,12,10,false);
            if(fittedUnit>=0){unitSp=fittedUnit;v.setTextViewTextSize(R.id.v2_unit,TypedValue.COMPLEX_UNIT_SP,unitSp);}
        }
        float factH=max(45,min(h*.30f,96));boolean fullFact=!m.detail.isEmpty()&&fittedSize(c,m.detail,facts,factH,12,10,false)<0;
        int factId=fullFact?R.id.v2_detail_full:R.id.v2_detail;visible(v,fullFact?R.id.v2_detail:R.id.v2_detail_full,false);float targetW=fullFact?sw-14:facts;
        String fact=m.detail;if(fittedSize(c,fact,targetW,factH,12,10,false)<0&&fact.contains(" · "))fact="До "+fact.substring(fact.lastIndexOf(" · ")+3);
        String paintedFact=fit(c,v,factId,fact,targetW,factH,12,10,false);
        text(v,factId,paintedFact,bg);v.setContentDescription(factId,m.detail);v.setInt(factId,"setBackgroundResource",style(c,theme,"sel"));
        boolean showScale=m.scaleValue>=0&&Double.isFinite(m.scaleValue)&&h>=136;visible(v,R.id.v2_value_scale,showScale);if(showScale){v.setImageViewBitmap(R.id.v2_value_scale,measureBar(c,sw,m.scaleValue,bg,fg,factor));v.setContentDescription(R.id.v2_value_scale,m.scaleDescription);}

        String kicker=statusLabel(kind,m);if(kicker.contains(" · ауд. ")&&textWidthDp(c,kicker,12)>tw){String[] head=kicker.split(" · ауд. ",2);String rooms=head[1];kicker=rooms.contains(" / ")?head[0]+" · "+JournalWidgetModelV2.counted(rooms.split(" / ").length,"кабинет","кабинета","кабинетов"):head[0];}if(!kind.equals("schedule")&&textWidthDp(c,kicker,12)>tw&&kicker.contains(" · "))kicker=kicker.split(" · ",2)[0];Measured kickerFit=kind.equals("schedule")&&!m.consistency.isEmpty()
                ?measuredStatus(c,kind,m,tw,48,12)
                :measured(c,new String[]{roomStatus(kind,m),kicker,shortKicker(kicker)},tw,38,12,10,false,1);if(kicker.equals(m.title))kickerFit=null;place(v,R.id.v2_kicker,kickerFit,fg,m.kicker+(m.consistency.isEmpty()?"":" · "+m.consistency));text(v,R.id.v2_number,m.timed?"":nm,fg);text(v,R.id.v2_countdown,m.timed?nm:"",fg);v.setTextViewTextSize(m.timed?R.id.v2_countdown:R.id.v2_number,TypedValue.COMPLEX_UNIT_SP,numberSize);
        String extra=m.stats;
        boolean tiles=!panel&&!wide&&h>=310&&w>=245&&scale<=1.55f&&kind.equals("now")&&!strict&&!m.stats.isEmpty();visible(v,R.id.v2_metric_tiles,tiles);
        if(tiles)for(int i=0;i<3;i++){int tile=res(c,"id","v2_tile_"+i),lab=res(c,"id","v2_tile_label_"+i),val=res(c,"id","v2_tile_value_"+i);visible(v,tile,!m.metricValues[i].isEmpty());v.setInt(tile,"setBackgroundResource",style(c,theme,"row"));text(v,lab,new String[]{"Средний балл","Пропуски","Задания"}[i],fg);text(v,val,m.metricValues[i],fg);}
        text(v,R.id.v2_stats,(!panel&&!wide&&h>=310)?(tiles?"":extra):"",fg);
        boolean rail=m.rail&&sw>=117&&!(w<245&&h<=225)&&h>=(wide?175:205)*min(1.7f,scale);visible(v,R.id.v2_rail,rail);
        if(rail)renderRail(c,v,m,now,sw,density,factor,theme,colors,!wide&&!panel);
        refreshControl(c,v,id,theme,m.refreshDay,now,refresh,interactive);
        int used=wide?0:(nm.isEmpty()?92:112)+(rail?38:0)+(showScale?9:0)+(fullFact?28:0)+(tiles?45:extra.isEmpty()?0:22);float rowH=(h-24-used);
        int limit=wide?wideLimit:min(lessonList(kind)?4:kind.equals("week")?7:h>=470?8:4,max(0,(int)(rowH/(isAction?51:max(39,40*scale)))));
        boolean lessonRows=lessonList(kind);
        if(lessonRows){
            // Exact native sizes of the *displayed* header, countdown/value,
            // context and footer. The typeface and number size stay unchanged;
            // only admit rows that fit the actual remaining physical pixels.
            int pane=ui(c,h)-2*ui(c,pad);
            int header=max(max(noBadge?0:ui(c,32),refresh?ui(c,48):0),
                fittedLines(c,title,tw,titleH,first,10,true)+(kickerFit==null?0:ui(c,kickerFit.dp)));
            int unitPx=unit.isEmpty()?0:actualLines(c,unit,max(10,facts),unitSp,false,1)+2*ui(c,2);
            int factPx=paintedFact.isEmpty()?0:fittedLines(c,paintedFact,targetW,factH,12,10,false)+2*ui(c,3)+ui(c,3);
            int reading=displayLine(c,nm,(int)numberSize,m.timed);
            int metric=ui(c,5)+ui(c,4)+max(reading,unitPx+(fullFact?0:factPx));
            int summary=header+metric+(fullFact?factPx:0)+(showScale?ui(c,9):0)+(rail?ui(c,38):0);
            int footer=lessonFooter(c,m,bodyW,tiles,!panel&&!wide&&h>=310&&!tiles&&!extra.isEmpty());
            // If a genuinely constrained wide summary cannot contain its
            // optional DayBar, keep the full date and real reading instead of
            // clipping their text (normal medium widgets retain it).
            if(wide&&rail&&summary>pane-footer-2){visible(v,R.id.v2_rail,false);rail=false;summary-=ui(c,38);}
            limit=lessonCapacityPixels(pane,footer,summary,ui(c,3),ui(c,36),ui(c,2),wide);
            // Do not admit additional rows in the wide left-only layout; when
            // the standard 4x2 family fits, the measured limit remains four.
            if(wide&&!split)limit=0;
        }
        if(panel&&w<245&&h<=225)limit=0;
        if(kind.equals("actions")&&limit<3&&!small){
            // Preserve all three independent actions even when the primary counter will not fit.
            visible(v,R.id.v2_metric,false);limit=3;
        }
        if(kind.equals("week")&&limit>0&&limit<rows.size()){
            int selected=0;for(int j=0;j<rows.size();j++)if(rows.get(j).selected){selected=j;break;}
            int begin=max(0,min(rows.size()-limit,selected-1));rows=rows.subList(begin,begin+limit);
        }
        v.removeAllViews(R.id.v2_rows);int count=min(limit,rows.size());visible(v,R.id.v2_rows,count>0);
        float rw=wide?bodyW*.5f-8:bodyW;
        for(int i=0;i<count;i++){JournalWidgetModelV2.Row r=rows.get(i);
            RemoteViews cell=new RemoteViews(c.getPackageName(),isAction?R.layout.v2_widget_action_row:lessonRows?R.layout.v2_widget_lesson_row:R.layout.v2_widget_row);int ink=r.selected?bg:fg;
            cell.setInt(R.id.v2_row,"setBackgroundResource",style(c,theme,r.selected?"sel":"row"));String leadText=visibleLead(kind,r),tailText=visibleTail(kind,r);text(cell,R.id.v2_lead,leadText,ink);
            boolean tail=rw>195&&!tailText.isEmpty();
            float lead=leadText.isEmpty()?0:leadWidth(c,leadText)+5,twTail=textWidthDp(c,tailText,11)+3;
            // The compact lesson row must be no taller than its measured
            // allocation. A very long room list remains in spoken metadata;
            // it cannot steal the real subject's column or wrap out of bounds.
            if(lessonRows&&(twTail>rw-15-lead-38||tailText.contains("\n")))tail=false;
            float avail=rw-15-lead-(tail?twTail:0);
            float rh=lessonRows?max(1,(ui(c,36)-2)/c.getResources().getDisplayMetrics().density):max(40,min(64,46*scale));
            if(lessonRows&&!leadText.isEmpty()){
                // The time/lesson number must itself fit one native line;
                // account for its measured height, not only the subject.
                Measured leadFit=measured(c,new String[]{leadText},max(1,lead-2),rh,12,10,false,1);
                place(cell,R.id.v2_lead,leadFit,ink,leadText);
                if(leadFit==null)avail+=lead;
            }
            Measured tailFit=null;
            if(lessonRows&&tail){
                tailFit=measured(c,new String[]{tailText},max(1,twTail),rh,11,10,false,1);
                if(tailFit==null){tail=false;avail+=twTail;}
            }
            if(tail&&fittedSize(c,r.text,avail,rh,15,10,false)<0){tail=false;avail+=twTail;}
            if(lessonRows)place(cell,R.id.v2_tail,tail?tailFit:null,ink,tailText);
            else text(cell,R.id.v2_tail,tail?tailText:"",ink);
            text(cell,R.id.v2_row_title,fit(c,cell,R.id.v2_row_title,r.text,max(38,avail),rh,15,10,false),ink);cell.setContentDescription(R.id.v2_row,r.lead.replace("неуваж.","неуважительный пропуск").replace("уваж.","уважительный пропуск").replace("не указ.","причина не указана")+". "+r.text+(r.tail.isEmpty()?"":". "+r.tail));if(interactive)cell.setOnClickPendingIntent(R.id.v2_row,open(c,id,r.route));v.addView(R.id.v2_rows,cell);
        }return v;
    }
}
