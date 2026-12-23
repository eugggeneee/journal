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
    private int id;private String kind;private Spinner colors,dates;private final Switch[] switches=new Switch[SWITCHES.length];private String exact="";private TextView dateChoice;
    @Override public void onCreate(Bundle state){super.onCreate(state);setResult(RESULT_CANCELED);
        Intent i=getIntent();id=i.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,AppWidgetManager.INVALID_APPWIDGET_ID);
        if(id==AppWidgetManager.INVALID_APPWIDGET_ID||(kind=kind(this,id))==null){finish();return;}
        JSONObject cfg=options(this,id);if(state!=null&&state.getInt("id",-1)==id)cfg=validateConfig(object(state.getString("draft","")));
        LinearLayout shell=new LinearLayout(this);shell.setOrientation(LinearLayout.VERTICAL);shell.setBackgroundColor(0xff121318);ScrollView sc=new ScrollView(this);shell.addView(sc,new LinearLayout.LayoutParams(-1,0,1));LinearLayout body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);body.setPadding(dp(20),dp(20),dp(20),dp(12));sc.addView(body);setContentView(shell);
        add(body,"Journal · Виджет",14);add(body,title(kind),30);add(body,"Эти параметры относятся только к этому виджету.",15);add(body,"Цвет",18);
        colors=spin(body,THEMES);colors.setContentDescription("Цвет виджета");colors.setSelection(Math.max(0,Arrays.asList(COLORS).indexOf(cfg.optString("color","dark"))));
        boolean lock=JournalWidgetV2Provider.locked(AppWidgetManager.getInstance(this).getAppWidgetOptions(id));
        if(kind.equals("schedule")){add(body,"День расписания",18);dates=spin(body,new String[]{"Сегодня","Завтра","Выбранная дата"});String selected=cfg.optString("scheduleDay","today");exact=date(selected)?selected:day(System.currentTimeMillis());dates.setSelection(date(selected)?2:selected.equals("tomorrow")?1:0);dateChoice=new Button(this);dateChoice.setText(exact);body.addView(dateChoice);dateChoice.setOnClickListener(v->{Calendar cal=Calendar.getInstance(ZONE,RU);try{cal.setTime(format("yyyy-MM-dd").parse(exact));}catch(Exception ignored){}new DatePickerDialog(this,(p,y,m,d)->{exact=String.format(Locale.ROOT,"%04d-%02d-%02d",y,m+1,d);dateChoice.setText(exact);},cal.get(Calendar.YEAR),cal.get(Calendar.MONTH),cal.get(Calendar.DAY_OF_MONTH)).show();});dates.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){public void onNothingSelected(AdapterView<?> v){}public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){dateChoice.setVisibility(pos==2?View.VISIBLE:View.GONE);}});}
        for(int n=0;n<switches.length;n++){String k=SWITCHES[n];Switch sw=new Switch(this);switches[n]=sw;sw.setMinHeight(dp(52));sw.setText(LABELS[n]);sw.setTextSize(16);sw.setTextColor(Color.WHITE);sw.setChecked(cfg.optBoolean(k));body.addView(sw);if(lock&&(k.equals("hidePersonal")||k.equals("rooms")||k.equals("illustration")||k.equals("bottomStats"))){sw.setChecked(k.equals("hidePersonal"));sw.setEnabled(false);}}
        if(lock)add(body,"На экране блокировки личные данные скрыты всегда.",14);
        if(kind.equals("now")&&!lock&&android.os.Build.VERSION.SDK_INT>=36){Button live=new Button(this);boolean active=JournalWidgetLiveV2.active(this);live.setText(active?"Открепить текущую пару":"Следить за текущей парой");body.addView(live);live.setOnClickListener(v->{boolean running=JournalWidgetLiveV2.active(this);boolean ok=running?JournalWidgetLiveV2.stop(this):JournalWidgetLiveV2.track(this,null);if(!ok)Toast.makeText(this,"Нет подтверждённой текущей пары или уведомления отключены",Toast.LENGTH_LONG).show();live.setText(JournalWidgetLiveV2.active(this)?"Открепить текущую пару":"Следить за текущей парой");});}
        Button save=new Button(this);save.setText("Сохранить");shell.addView(save);save.setOnClickListener(v->{if(!kind.equals(kind(this,id))){finish();return;}prefs(this).edit().putString(prefKey(id),draft().toString()).apply();
            AppWidgetManager manager=AppWidgetManager.getInstance(this);JournalWidgetV2Provider.EXEC.execute(()->{try{JournalWidgetV2Provider.renderOne(getApplicationContext(),id,kind,System.currentTimeMillis());}finally{runOnUiThread(()->{setResult(RESULT_OK,new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id));finish();});}});
        });
    }
    private int dp(int d){return JournalWidgetRenderV2.ui(this,d);}
    private TextView add(LinearLayout l,String s,int sp){TextView v=new TextView(this);v.setText(s);v.setTextSize(sp);v.setTextColor(Color.WHITE);v.setPadding(0,dp(9),0,dp(5));l.addView(v);return v;}
    private Spinner spin(LinearLayout l,String[] labels){Spinner v=new Spinner(this);ArrayAdapter<String> a=new ArrayAdapter<>(this,android.R.layout.simple_spinner_item,labels);a.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);v.setAdapter(a);v.setMinimumHeight(dp(48));l.addView(v);return v;}
    private JSONObject draft(){JSONObject o=new JSONObject();try{o.put("color",COLORS[colors.getSelectedItemPosition()]);for(int n=0;n<SWITCHES.length;n++)o.put(SWITCHES[n],switches[n].isChecked());int d=dates==null?0:dates.getSelectedItemPosition();o.put("scheduleDay",d==2?exact:d==1?"tomorrow":"today");}catch(JSONException impossible){throw new AssertionError(impossible);}return o;}
    @Override public void onSaveInstanceState(Bundle b){if(colors!=null){b.putInt("id",id);b.putString("draft",draft().toString());}super.onSaveInstanceState(b);}
}
