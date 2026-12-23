package eugggeneee.journal;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.graphics.Color;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

/** Standard host configuration activity; no extras with sensitive data nor global checkboxes. */
public final class JournalWidgetConfigureV2 extends Activity {
    private int id;private String kind;private Spinner dates;private int colorIndex=0,ink,surface,accent,accentInk;private TextView colorLabel;private final Button[] swatches=new Button[COLORS.length];private final Switch[] switches=new Switch[SWITCHES.length];private String exact="";private TextView dateChoice;
    static final int[][] SIZES={{180,96},{360,96},{180,180},{360,180},{360,380},{360,560},{720,340}};
    private FrameLayout preview;private int sizeMode=3;private boolean ready,lock;private String lastPreview="";
    private final Runnable repaint=()->paintPreview();
    @Override public void onCreate(Bundle state){super.onCreate(state);setResult(RESULT_CANCELED);
        Intent i=getIntent();id=i.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,AppWidgetManager.INVALID_APPWIDGET_ID);
        if(id==AppWidgetManager.INVALID_APPWIDGET_ID||(kind=kind(this,id))==null){finish();return;}
        JSONObject cfg=options(this,id);if(state!=null&&state.getInt("id",-1)==id)cfg=validateConfig(object(state.getString("draft","")));
        boolean dark=(getResources().getConfiguration().uiMode&android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES;ink=dark?0xffeeeef7:0xff1a1b25;surface=dark?0xff23242e:0xffeff0fa;accent=dark?0xffb9c4ff:0xff45558e;accentInk=dark?0xff202d60:Color.WHITE;
        LinearLayout shell=new LinearLayout(this);shell.setOrientation(LinearLayout.VERTICAL);shell.setBackgroundColor(dark?0xff121318:0xfffaf9ff);ScrollView sc=new ScrollView(this);shell.addView(sc,new LinearLayout.LayoutParams(-1,0,1));LinearLayout body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);body.setPadding(dp(20),dp(20),dp(20),dp(12));sc.addView(body);setContentView(shell);
        if(android.os.Build.VERSION.SDK_INT>=30){shell.setOnApplyWindowInsetsListener((view,insets)->{android.graphics.Insets bars=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());view.setPadding(bars.left,bars.top,bars.right,bars.bottom);return insets;});shell.requestApplyInsets();}
        else shell.setFitsSystemWindows(true);
        if(android.os.Build.VERSION.SDK_INT>=30&&getWindow().getInsetsController()!=null){int appearance=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;getWindow().getInsetsController().setSystemBarsAppearance(dark?0:appearance,appearance);}
        add(body,"Виджеты Journal",14);add(body,title(kind),28);
        preview=new FrameLayout(this);preview.setContentDescription("Предпросмотр виджета");body.addView(preview,new LinearLayout.LayoutParams(-1,dp(180)));
        Spinner sizes=spin(body,new String[]{"Размер: 2 × 1","Размер: 4 × 1","Размер: 2 × 2","Размер: 4 × 2","Размер: 4 × 4","Размер: 4 × 6","Размер: планшет"});sizes.setContentDescription("Размер предпросмотра, не изменяет размер на рабочем столе");
        Bundle host=AppWidgetManager.getInstance(this).getAppWidgetOptions(id);int w=host.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,360),h=host.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,180);sizeMode=state!=null?Math.max(0,Math.min(SIZES.length-1,state.getInt("size",3))):w>=590?6:h<110?(w<240?0:1):w<240?2:h<240?3:h>=470?5:4;sizes.setSelection(sizeMode);
        sizes.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){public void onNothingSelected(AdapterView<?> v){}public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){sizeMode=pos;enqueuePreview();}});
        preview.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,orr,ob)->{if(r-l!=orr-ol)enqueuePreview();});colorLabel=add(body,"Цвет",16);
        colorIndex=Math.max(0,Arrays.asList(COLORS).indexOf(cfg.optString("color","dark")));HorizontalScrollView strip=new HorizontalScrollView(this);strip.setHorizontalScrollBarEnabled(false);LinearLayout palette=new LinearLayout(this);strip.addView(palette);body.addView(strip);
        for(int n=0;n<COLORS.length;n++){final int index=n;Button chip=new Button(this);swatches[n]=chip;chip.setAllCaps(false);chip.setPadding(0,0,0,0);chip.setMinWidth(0);chip.setMinimumWidth(0);chip.setMinHeight(dp(48));chip.setContentDescription(THEMES[n]);chip.setOnClickListener(v->{colorIndex=index;drawPalette();enqueuePreview();});chip.setAccessibilityDelegate(new View.AccessibilityDelegate(){@Override public void onInitializeAccessibilityNodeInfo(View view,android.view.accessibility.AccessibilityNodeInfo node){super.onInitializeAccessibilityNodeInfo(view,node);node.setClassName(RadioButton.class.getName());node.setCheckable(true);node.setChecked(index==colorIndex);}});palette.addView(chip,new LinearLayout.LayoutParams(dp(48),dp(48)));}
        drawPalette();
        lock=JournalWidgetV2Provider.locked(AppWidgetManager.getInstance(this).getAppWidgetOptions(id));
        if(kind.equals("schedule")){add(body,"День расписания",18);dates=spin(body,new String[]{"Сегодня","Завтра","Выбранная дата"});String selected=cfg.optString("scheduleDay","today");exact=date(selected)?selected:day(System.currentTimeMillis());dates.setSelection(date(selected)?2:selected.equals("tomorrow")?1:0);dateChoice=new Button(this);dateChoice.setText(exact);body.addView(dateChoice);dateChoice.setOnClickListener(v->{Calendar cal=Calendar.getInstance(ZONE,RU);try{cal.setTime(format("yyyy-MM-dd").parse(exact));}catch(Exception ignored){}DatePickerDialog picker=new DatePickerDialog(this,(p,y,m,d)->{exact=String.format(Locale.ROOT,"%04d-%02d-%02d",y,m+1,d);dateChoice.setText(exact);enqueuePreview();},cal.get(Calendar.YEAR),cal.get(Calendar.MONTH),cal.get(Calendar.DAY_OF_MONTH));Calendar local=Calendar.getInstance();local.clear();local.set(2020,Calendar.JANUARY,1);picker.getDatePicker().setMinDate(local.getTimeInMillis());local.clear();local.set(2100,Calendar.JANUARY,1,23,59,59);picker.getDatePicker().setMaxDate(local.getTimeInMillis());picker.show();});dates.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){public void onNothingSelected(AdapterView<?> v){}public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){dateChoice.setVisibility(pos==2?View.VISIBLE:View.GONE);enqueuePreview();}});}
        for(int n=0;n<switches.length;n++){String k=SWITCHES[n];Switch sw=new Switch(this);switches[n]=sw;sw.setMinHeight(dp(52));sw.setText(LABELS[n]);sw.setTextSize(16);sw.setTextColor(ink);sw.setPadding(dp(13),dp(5),dp(9),dp(5));sw.setBackground(round(surface,12));sw.setChecked(cfg.optBoolean(k));LinearLayout.LayoutParams rowLp=new LinearLayout.LayoutParams(-1,-2);rowLp.topMargin=dp(3);body.addView(sw,rowLp);if(!applies(kind,k))sw.setVisibility(View.GONE);if(lock&&(k.equals("hidePersonal")||k.equals("rooms")||k.equals("illustration")||k.equals("bottomStats"))){sw.setChecked(k.equals("hidePersonal"));sw.setEnabled(false);}}
        for(Switch item:switches)item.setOnCheckedChangeListener((view,checked)->enqueuePreview());ready=true;enqueuePreview();
        if(lock)add(body,"На экране блокировки личные данные скрыты всегда.",14);
        if(kind.equals("now")&&!lock&&android.os.Build.VERSION.SDK_INT>=36){Button live=new Button(this);boolean active=JournalWidgetLiveV2.active(this);live.setText(active?"Открепить текущую пару":"Следить за текущей парой");body.addView(live);live.setOnClickListener(v->{boolean running=JournalWidgetLiveV2.active(this);boolean ok=running?JournalWidgetLiveV2.stop(this):JournalWidgetLiveV2.track(this,null);if(!ok)Toast.makeText(this,"Нет подтверждённой текущей пары или уведомления отключены",Toast.LENGTH_LONG).show();live.setText(JournalWidgetLiveV2.active(this)?"Открепить текущую пару":"Следить за текущей парой");});}
        Button save=new Button(this);save.setText("Сохранить");save.setAllCaps(false);save.setMinHeight(dp(50));save.setTextSize(17);save.setTextColor(accentInk);save.setBackground(round(accent,28));LinearLayout.LayoutParams saveLp=new LinearLayout.LayoutParams(-1,-2);saveLp.setMargins(dp(20),dp(6),dp(20),dp(8));shell.addView(save,saveLp);save.setOnClickListener(v->{if(!kind.equals(kind(this,id))){finish();return;}prefs(this).edit().putString(prefKey(id),draft().toString()).apply();
            AppWidgetManager manager=AppWidgetManager.getInstance(this);JournalWidgetV2Provider.EXEC.execute(()->{try{JournalWidgetV2Provider.renderOne(getApplicationContext(),id,kind,System.currentTimeMillis());}finally{runOnUiThread(()->{setResult(RESULT_OK,new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id));finish();});}});
        });
    }
    private android.graphics.drawable.GradientDrawable round(int fill,int radius){android.graphics.drawable.GradientDrawable d=new android.graphics.drawable.GradientDrawable();d.setColor(fill);d.setCornerRadius(dp(radius));return d;}
    private void drawPalette(){colorLabel.setText("Цвет · "+THEMES[colorIndex]);for(int i=0;i<swatches.length;i++){Button b=swatches[i];if(b==null)continue;int[] p=JournalWidgetRenderV2.palette(this,COLORS[i]);android.graphics.drawable.GradientDrawable ball=round(p[0],22);ball.setStroke(dp(i==colorIndex?3:1),i==colorIndex?accent:0xff777782);b.setBackground(new android.graphics.drawable.InsetDrawable(ball,dp(4)));b.setText(i==colorIndex?"✓":"");b.setTextColor(p[1]);b.setTextSize(17);b.setSelected(i==colorIndex);}}
    static boolean applies(String kind,String setting){
        switch(setting){
            case "rooms":case "showTimes":case "tomorrowAfter":return "now".equals(kind)||"schedule".equals(kind);
            case "bottomStats":case "countBreaks":return "now".equals(kind);
            case "illustration":case "hidePersonal":return true;
            default:return false;
        }
    }
    private void enqueuePreview(){if(!ready||preview==null)return;preview.removeCallbacks(repaint);preview.postOnAnimation(repaint);}
    private void paintPreview(){
        if(!ready||isFinishing()||isDestroyed()||preview.getWidth()<=0)return;
        int[] sz=SIZES[sizeMode];int fullW=dp(sz[0]),fullH=dp(sz[1]),available=preview.getWidth();
        int cap=dp(Math.max(138,Math.min(420,(int)(getResources().getConfiguration().screenHeightDp*.42f))));
        float scale=Math.min(1f,Math.min((float)available/fullW,(float)cap/fullH));
        int scaledW=Math.round(fullW*scale),hp=Math.round(fullH*scale);
        JSONObject opts=draft();long now=System.currentTimeMillis();String signature=sizeMode+":"+available+":"+hp+":"+opts.toString()+":"+(now/60000);
        if(lastPreview.equals(signature))return;lastPreview=signature;
        ViewGroup.LayoutParams lp=preview.getLayoutParams();if(lp.height!=hp){lp.height=hp;preview.setLayoutParams(lp);}
        // Preserve launcher layout in the selected dp family; only scale the finished native view.
        RemoteViews rv=JournalWidgetRenderV2.preview(this,id,kind,sz[0],sz[1],lock,now,opts);View content=rv.apply(this,preview);
        content.setPivotX(0);content.setPivotY(0);content.setScaleX(scale);content.setScaleY(scale);
        FrameLayout.LayoutParams box=new FrameLayout.LayoutParams(fullW,fullH,Gravity.TOP|Gravity.LEFT);box.leftMargin=(available-scaledW)/2;
        preview.removeAllViews();preview.addView(content,box);
    }
    @Override public void onDestroy(){ready=false;if(preview!=null)preview.removeCallbacks(repaint);super.onDestroy();}
    private int dp(int d){return JournalWidgetRenderV2.ui(this,d);}
    private TextView add(LinearLayout l,String s,int sp){TextView v=new TextView(this);v.setText(s);v.setTextSize(sp);v.setTextColor(ink);v.setPadding(0,dp(9),0,dp(5));l.addView(v);return v;}
    private Spinner spin(LinearLayout l,String[] labels){Spinner v=new Spinner(this);ArrayAdapter<String> a=new ArrayAdapter<>(this,android.R.layout.simple_spinner_item,labels);a.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);v.setAdapter(a);v.setMinimumHeight(dp(48));l.addView(v);return v;}
    private JSONObject draft(){JSONObject o=new JSONObject();try{o.put("color",COLORS[colorIndex]);for(int n=0;n<SWITCHES.length;n++)o.put(SWITCHES[n],switches[n].isChecked());int d=dates==null?0:dates.getSelectedItemPosition();o.put("scheduleDay",d==2?exact:d==1?"tomorrow":"today");}catch(JSONException impossible){throw new AssertionError(impossible);}return o;}
    @Override public void onSaveInstanceState(Bundle b){if(ready){b.putInt("id",id);b.putInt("size",sizeMode);b.putString("draft",draft().toString());}super.onSaveInstanceState(b);}
}
