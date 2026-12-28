package eugggeneee.journal;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.*;
import android.os.Build;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

/** Standard host configuration activity with a Journal-styled, per-instance draft. */
public final class JournalWidgetConfigureV2 extends Activity {
    private static final int OUTER=28, INNER=8, INSET=16, SEAM=2, GROUP_GAP=20, MAX_WIDTH=600;
    static final int[][] SIZES={{180,96},{360,96},{180,180},{360,180},{360,380},{360,560},{720,340}};
    private int id,colorIndex=0,ink,surface,accent,accentInk,variant,outline,outlineVariant,page,high;
    private String kind,exact="",lastPreview="";
    private Spinner dates,motifs;
    private TextView colorLabel,dateChoice,motifHint;
    private final Button[] swatches=new Button[COLORS.length];
    private final Switch[] switches=new Switch[SWITCHES.length];
    private FrameLayout preview;
    private int sizeMode=3;
    private boolean ready,lock,saving,resumed;
    private Button save,cancel;
    private int paletteColumns;
    private final Runnable repaint=()->paintPreview();
    private final Runnable clockTick=()->{invalidatePreview();planPreviewTick();};
    private final SharedPreferences.OnSharedPreferenceChangeListener refreshPreview=(preferences,key)->{
        if(key==null||key.equals("snapshot")||key.equals("lock")||key.equals(EPOCH)||
            key.equals("flutter.widgetV2Rooms")||key.equals("flutter.widgetV2Personal"))
            runOnUiThread(this::invalidatePreview);
    };

    @Override public void onCreate(Bundle state){
        super.onCreate(state);setResult(RESULT_CANCELED);
        Intent i=getIntent();id=i.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,AppWidgetManager.INVALID_APPWIDGET_ID);
        if(id==AppWidgetManager.INVALID_APPWIDGET_ID||(kind=kind(this,id))==null){finish();return;}
        JSONObject cfg=options(this,id);
        if(state!=null&&state.getInt("id",-1)==id)cfg=validateConfig(object(state.getString("draft","")));
        boolean dark=(getResources().getConfiguration().uiMode&android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES;
        // Exact standard roles from lib/core/palette.dart, independent of the chosen widget colour.
        page=dark?0xff121318:0xfffbf8ff;surface=dark?0xff1b1b21:0xfff5f2fa;
        high=dark?0xff292a2f:0xffe9e7ef;ink=dark?0xffe3e1e9:0xff1b1b21;
        variant=dark?0xffc6c5d0:0xff45464f;outline=dark?0xff90909a:0xff767680;
        outlineVariant=dark?0xff45464f:0xffc6c5d0;
        accent=dark?0xffb8c3ff:0xff4f5b92;accentInk=dark?0xff202c61:Color.WHITE;

        LinearLayout shell=column();shell.setBackgroundColor(page);
        WidthCap bar=new WidthCap();shell.addView(bar,new LinearLayout.LayoutParams(-1,-2));
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);scroll.setClipToPadding(false);
        shell.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        WidthCap container=new WidthCap();scroll.addView(container,new ScrollView.LayoutParams(-1,-2));
        LinearLayout body=column();body.setPadding(dp(INSET),dp(12),dp(INSET),dp(INSET));container.setContent(body);
        WidthCap footer=new WidthCap();shell.addView(footer,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout controls=column();controls.setPadding(dp(INSET),dp(8),dp(INSET),dp(8));footer.setContent(controls);
        setContentView(shell);
        if(Build.VERSION.SDK_INT>=30){
            // Own edge-to-edge insets exactly once, including API 30–34
            // where the default decor may otherwise pad on our behalf.
            getWindow().setDecorFitsSystemWindows(false);
            shell.setOnApplyWindowInsetsListener((view,insets)->{
                android.graphics.Insets bars=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());
                view.setPadding(bars.left,bars.top,bars.right,bars.bottom);return insets;
            });
            shell.requestApplyInsets();
            WindowInsetsController controller=getWindow().getInsetsController();
            if(controller!=null){
                int appearance=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(dark?0:appearance,appearance);
            }
        }else shell.setFitsSystemWindows(true);
        getWindow().setStatusBarColor(page);getWindow().setNavigationBarColor(page);
        if(Build.VERSION.SDK_INT<30){
            int flags=dark?0:View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if(Build.VERSION.SDK_INT>=26&&!dark)flags|=View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            getWindow().getDecorView().setSystemUiVisibility(flags);
        }

        // Journal SubHeader: a visible cancel action, a large heading and no decorative underlay.
        LinearLayout header=new LinearLayout(this);header.setOrientation(LinearLayout.HORIZONTAL);header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(INSET),dp(4),dp(INSET),dp(4));bar.setContent(header);
        TextView heading=text("Виджеты Journal",14,700,ink);header.addView(heading,new LinearLayout.LayoutParams(0,-2,1));
        cancel=button("Отмена",14,700,accent);cancel.setMinHeight(dp(48));cancel.setPadding(dp(12),0,dp(12),0);
        cancel.setBackground(ripple(page,OUTER,OUTER,OUTER,OUTER,accent));
        header.addView(cancel,new LinearLayout.LayoutParams(-2,-2));
        cancel.setOnClickListener(v->{if(!saving)finish();});
        TextView typeTitle=text(title(kind),24,900,ink);body.addView(typeTitle);
        TextView note=text("Настройки только этого виджета",14,400,variant);body.addView(note);
        section(body,"Предпросмотр");
        preview=new FrameLayout(this);preview.setContentDescription("Предпросмотр виджета");
        body.addView(preview,new LinearLayout.LayoutParams(-1,dp(180)));
        preview.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,orr,ob)->{if(r-l!=orr-ol)enqueuePreview();});
        Spinner sizes=spin(new String[]{"Размер: 2 × 1","Размер: 4 × 1","Размер: 2 × 2","Размер: 4 × 2","Размер: 4 × 4","Размер: 4 × 6","Размер: планшет"});
        sizes.setContentDescription("Размер предпросмотра, не изменяет размер на рабочем столе");
        segment(body,sizes,0,1,8);
        Bundle host=AppWidgetManager.getInstance(this).getAppWidgetOptions(id);
        int w=host.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,360),h=host.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,180);
        sizeMode=state!=null?Math.max(0,Math.min(SIZES.length-1,state.getInt("size",3))):w>=590?6:h<110?(w<240?0:1):w<240?2:h<240?3:h>=470?5:4;
        sizes.setSelection(sizeMode);
        sizes.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
            public void onNothingSelected(AdapterView<?> v){}
            public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){sizeMode=pos;enqueuePreview();}
        });

        colorLabel=section(body,"Цвет");
        colorIndex=Math.max(0,Arrays.asList(COLORS).indexOf(cfg.optString("color","dark")));
        // Four columns on narrow screens, eight on wider screens. Every swatch keeps a 48dp hit target.
        LinearLayout palette=column();body.addView(palette,new LinearLayout.LayoutParams(-1,-2));
        for(int n=0;n<COLORS.length;n++){
            final int index=n;
            Button chip=button("",17,700,ink);swatches[n]=chip;
            chip.setPadding(0,0,0,0);chip.setMinWidth(0);chip.setMinimumWidth(0);chip.setMinHeight(0);chip.setMinimumHeight(0);
            chip.setContentDescription(THEMES[n]);chip.setOnClickListener(v->{colorIndex=index;drawPalette();enqueuePreview();});
            chip.setAccessibilityDelegate(new View.AccessibilityDelegate(){
                @Override public void onInitializeAccessibilityNodeInfo(View view,android.view.accessibility.AccessibilityNodeInfo node){
                    super.onInitializeAccessibilityNodeInfo(view,node);node.setClassName(RadioButton.class.getName());node.setCheckable(true);node.setChecked(index==colorIndex);
                }
            });
        }
        arrangePalette(palette,columnsFor(dp(Math.min(MAX_WIDTH,getResources().getConfiguration().screenWidthDp)-2*INSET)));
        palette.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,orr,ob)->{
            if(r-l>0){int next=columnsFor(r-l);if(next!=paletteColumns)palette.post(()->{if(next!=paletteColumns)arrangePalette(palette,next);});}
        });
        drawPalette();

        lock=JournalWidgetV2Provider.locked(host);
        section(body,"Фон виджета");
        String[] patternLabels=new String[MOTIF_LABELS.length];
        for(int n=0;n<patternLabels.length;n++)
            patternLabels[n]=MOTIFS[n].equals("solid")?MOTIF_LABELS[n]:MOTIFS[n]+" · "+MOTIF_LABELS[n];
        motifs=spin(patternLabels);
        motifs.setContentDescription("Узор фона");
        segment(body,motifs,0,1,0);
        // A protected host suppresses rendering and disables editing, but
        // does not change the stored choice on an unrelated settings save.
        motifs.setSelection(configuredMotifSelection(cfg));
        motifHint=text("",14,400,variant);motifHint.setPadding(dp(INSET),dp(8),dp(INSET),0);
        motifHint.setVisibility(View.GONE);body.addView(motifHint);
        motifs.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
            public void onNothingSelected(AdapterView<?> v){}
            public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){enqueuePreview();}
        });
        if(kind.equals("schedule")){
            section(body,"День расписания");
            dates=spin(new String[]{"Сегодня","Завтра","Выбранная дата"});
            segment(body,dates,0,1,0);
            String selected=cfg.optString("scheduleDay","today");
            exact=date(selected)?selected:day(System.currentTimeMillis());
            dates.setSelection(date(selected)?2:selected.equals("tomorrow")?1:0);
            dateChoice=button(exact,16,700,ink);dateChoice.setMinHeight(dp(56));dateChoice.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);dateChoice.setPadding(dp(INSET),dp(12),dp(INSET),dp(12));
            segment(body,dateChoice,0,1,SEAM);
            dateChoice.setOnClickListener(v->{
                Calendar cal=Calendar.getInstance(ZONE,RU);try{cal.setTime(format("yyyy-MM-dd").parse(exact));}catch(Exception ignored){}
                DatePickerDialog picker=new DatePickerDialog(this,(p,y,m,d)->{
                    exact=String.format(Locale.ROOT,"%04d-%02d-%02d",y,m+1,d);dateChoice.setText(exact);enqueuePreview();
                },cal.get(Calendar.YEAR),cal.get(Calendar.MONTH),cal.get(Calendar.DAY_OF_MONTH));
                Calendar local=Calendar.getInstance();local.clear();local.set(2020,Calendar.JANUARY,1);picker.getDatePicker().setMinDate(local.getTimeInMillis());local.clear();local.set(2100,Calendar.JANUARY,1,23,59,59);picker.getDatePicker().setMaxDate(local.getTimeInMillis());picker.show();
            });
            dateChoice.setVisibility(dates.getSelectedItemPosition()==2?View.VISIBLE:View.GONE);
            dates.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
                public void onNothingSelected(AdapterView<?> v){}
                public void onItemSelected(AdapterView<?> v,View row,int pos,long ix){dateChoice.setVisibility(pos==2?View.VISIBLE:View.GONE);enqueuePreview();}
            });
        }

        String[] labels={"Иллюстрации","Кабинеты","Время вместо номеров пар","Нижняя статистика","Скрывать личные данные","Отсчёт до обеда и перерывов","Показывать завтра после пар"};
        for(int n=0;n<switches.length;n++){
            String k=SWITCHES[n];Switch sw=new Switch(this);switches[n]=sw;
            sw.setMinHeight(dp(56));sw.setText(labels[n]);styleText(sw,16,700,ink);
            sw.setSingleLine(false);sw.setSwitchPadding(dp(12));sw.setSwitchMinWidth(dp(52));sw.setPadding(dp(INSET),dp(12),dp(INSET),dp(12));
            // The accessibility and native drag/switch contract are unchanged.
            // Replace the legacy narrow track with Journal's Material-shaped
            // 52 × 32 control; its checked thumb remains distinct at all tones.
            sw.setShowText(false);sw.setSplitTrack(false);sw.setThumbTintList(null);sw.setTrackTintList(null);
            sw.setTrackDrawable(new SwitchPart(false));sw.setThumbDrawable(new SwitchPart(true));
            sw.setChecked(cfg.optBoolean(k));
            if(lock&&(k.equals("hidePersonal")||k.equals("rooms")||k.equals("illustration")||k.equals("bottomStats"))){
                sw.setChecked(k.equals("hidePersonal"));sw.setEnabled(false);sw.setTextColor(variant);
            }
        }
        // The motif selector replaces the competing legacy illustration toggle.
        // Keep the old internal key for migration, not as a second user control.
        addGroup(body,"Отображение",1,2,3);
        addGroup(body,"Поведение расписания",5,6);
        addGroup(body,"Приватность",4);
        for(Switch item:switches)item.setOnCheckedChangeListener((view,checked)->{syncMotifAvailability();enqueuePreview();});
        syncMotifAvailability();
        ready=true;enqueuePreview();
        TextView privacy=text("На экране блокировки личные данные всегда скрыты.",14,400,variant);
        privacy.setPadding(dp(INSET),dp(8),dp(INSET),0);body.addView(privacy);

        if(kind.equals("now")&&!lock&&Build.VERSION.SDK_INT>=36){
            section(body,"Текущая пара");
            boolean[] tracking={JournalWidgetLiveV2.active(this)};
            Button live=button(tracking[0]?"Открепить текущую пару":"Следить за текущей парой",16,700,accent);
            live.setMinHeight(dp(56));live.setPadding(dp(INSET),dp(12),dp(INSET),dp(12));live.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
            segment(body,live,0,1,0);
            live.setOnClickListener(v->{
                boolean requestedStop=tracking[0];live.setEnabled(false);
                Context app=getApplicationContext();
                JournalWidgetV2Provider.EXEC.execute(()->{
                    boolean ok=requestedStop?JournalWidgetLiveV2.stop(app):JournalWidgetLiveV2.track(app,null);
                    boolean running=JournalWidgetLiveV2.active(app);
                    runOnUiThread(()->{
                        if(isFinishing()||isDestroyed())return;
                        tracking[0]=running;live.setEnabled(true);
                        if(!ok)Toast.makeText(this,requestedStop?"Не удалось остановить отслеживание":"Нет подтверждённой текущей пары или уведомления отключены",Toast.LENGTH_LONG).show();
                        live.setText(running?"Открепить текущую пару":"Следить за текущей парой");
                    });
                });
            });
        }

        save=button("Сохранить",14,700,accentInk);save.setMinHeight(dp(56));save.setPadding(dp(INSET),dp(10),dp(INSET),dp(10));save.setBackground(actionBackground());
        save.setTextColor(new ColorStateList(new int[][]{new int[]{-android.R.attr.state_enabled},new int[]{}},new int[]{variant,accentInk}));
        controls.addView(save,new LinearLayout.LayoutParams(-1,-2));
        save.setOnClickListener(v->{
            if(saving)return;
            if(!kind.equals(kind(this,id))){finish();return;}
            saving=true;save.setEnabled(false);cancel.setEnabled(false);
            JSONObject chosen=draft();
            JournalWidgetV2Provider.EXEC.execute(()->{
                boolean ok=JournalWidgetV2Provider.saveConfiguration(getApplicationContext(),id,kind,chosen,System.currentTimeMillis());
                runOnUiThread(()->{
                    if(isDestroyed()||isFinishing())return;
                    if(ok){setResult(RESULT_OK,new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id));finish();}
                    else{
                        saving=false;save.setEnabled(true);cancel.setEnabled(true);
                        if(!kind.equals(kind(this,id))){finish();return;}
                        Toast.makeText(this,"Не удалось обновить виджет. Повторите сохранение.",Toast.LENGTH_LONG).show();
                    }
                });
            });
        });
    }

    /** Native back and the visible cancel action share the existing RESULT_CANCELED contract. */
    @Override public void onBackPressed(){if(!saving)super.onBackPressed();}
    private LinearLayout column(){LinearLayout v=new LinearLayout(this);v.setOrientation(LinearLayout.VERTICAL);return v;}
    private final class WidthCap extends FrameLayout{
        WidthCap(){super(JournalWidgetConfigureV2.this);}
        void setContent(View v){addView(v,new FrameLayout.LayoutParams(-1,-2,Gravity.TOP|Gravity.CENTER_HORIZONTAL));}
        @Override protected void onMeasure(int ws,int hs){
            if(getChildCount()>0&&MeasureSpec.getMode(ws)!=MeasureSpec.UNSPECIFIED){
                FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)getChildAt(0).getLayoutParams();
                lp.width=Math.min(dp(MAX_WIDTH),MeasureSpec.getSize(ws)-getPaddingLeft()-getPaddingRight());lp.width=Math.max(0,lp.width);
            }
            super.onMeasure(ws,hs);
        }
    }
    private void styleText(TextView view,int sp,int weight,int color){
        Typeface base=JournalWidgetRenderV2.face(this);
        view.setTypeface(Build.VERSION.SDK_INT>=28?Typeface.create(base,weight,false):Typeface.create(base,weight>=700?Typeface.BOLD:Typeface.NORMAL));
        view.setTextColor(color);view.setTextSize(sp);view.setIncludeFontPadding(true);
    }
    private TextView text(String value,int sp,int weight,int color){
        TextView v=new TextView(this);v.setText(value);styleText(v,sp,weight,color);return v;
    }
    private Button button(String value,int sp,int weight,int color){
        Button b=new Button(this);b.setText(value);b.setAllCaps(false);styleText(b,sp,weight,color);
        b.setStateListAnimator(null);b.setElevation(0);b.setSingleLine(false);return b;
    }
    private TextView section(LinearLayout parent,String value){
        TextView v=text(value,14,700,accent);v.setPadding(dp(INSET),0,dp(INSET),dp(8));
        if(Build.VERSION.SDK_INT>=28)v.setAccessibilityHeading(true);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(GROUP_GAP);parent.addView(v,lp);return v;
    }
    private GradientDrawable corners(int fill,int tl,int tr,int br,int bl){
        GradientDrawable d=new GradientDrawable();d.setColor(fill);
        float a=dp(tl),b=dp(tr),c=dp(br),e=dp(bl);d.setCornerRadii(new float[]{a,a,b,b,c,c,e,e});
        return d;
    }
    private GradientDrawable round(int fill,int radius){return corners(fill,radius,radius,radius,radius);}
    private RippleDrawable ripple(int fill,int tl,int tr,int br,int bl,int color){
        return new RippleDrawable(ColorStateList.valueOf((color&0x00ffffff)|0x20000000),corners(fill,tl,tr,br,bl),corners(Color.WHITE,tl,tr,br,bl));
    }
    private void segment(LinearLayout parent,View view,int index,int count,int topGap){
        int top=index==0?OUTER:INNER,bottom=index==count-1?OUTER:INNER;
        view.setBackground(ripple(surface,top,top,bottom,bottom,ink));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(topGap);parent.addView(view,lp);
    }
    private void addGroup(LinearLayout body,String heading,int... indexes){
        ArrayList<Switch> visible=new ArrayList<>();
        for(int n:indexes)if(applies(kind,SWITCHES[n]))visible.add(switches[n]);
        if(visible.isEmpty())return;
        section(body,heading);
        for(int i=0;i<visible.size();i++)segment(body,visible.get(i),i,visible.size(),i==0?0:SEAM);
    }
    private Drawable actionBackground(){
        JournalSaveSurfaceV2 shape=new JournalSaveSurfaceV2(save,accent,high,dp(100),dp(16),dp(28));
        return new RippleDrawable(ColorStateList.valueOf((accentInk&0xffffff)|0x20000000),shape,null);
    }
    /** Optical roles for the actual native Switch; no bitmap, text scaling,
     * custom click action, or inherited legacy tint can change its outline. */
    private final class SwitchPart extends Drawable{
        private final boolean thumb;
        private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
        private boolean checked,enabled=true,pressed;
        SwitchPart(boolean thumb){this.thumb=thumb;}
        @Override public int getIntrinsicWidth(){return dp(thumb?24:52);}
        @Override public int getIntrinsicHeight(){return dp(thumb?24:32);}
        @Override public boolean getPadding(android.graphics.Rect out){
            if(thumb){out.set(0,0,0,0);return false;}
            out.set(dp(2),0,dp(2),0);return true;
        }
        @Override public boolean isStateful(){return true;}
        @Override protected boolean onStateChange(int[] states){
            boolean on=false,active=false,down=false;
            for(int s:states){on|=s==android.R.attr.state_checked;active|=s==android.R.attr.state_enabled;down|=s==android.R.attr.state_pressed;}
            boolean changed=checked!=on||enabled!=active||pressed!=down;checked=on;enabled=active;pressed=down;
            if(changed)invalidateSelf();return changed;
        }
        @Override public void draw(Canvas c){
            android.graphics.Rect b=getBounds();float x=b.exactCenterX(),y=b.exactCenterY();
            p.setStyle(Paint.Style.FILL);
            if(!thumb){
                float halfH=Math.min(dp(16),b.height()/2f),halfW=b.width()/2f;
                p.setColor(!enabled?high:checked?accent:page);
                c.drawRoundRect(x-halfW,y-halfH,x+halfW,y+halfH,halfH,halfH,p);
                if(!checked&&enabled){p.setColor(outline);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(dp(2));
                    float inset=p.getStrokeWidth()/2f;
                    c.drawRoundRect(x-halfW+inset,y-halfH+inset,x+halfW-inset,y+halfH-inset,halfH-inset,halfH-inset,p);}
            }else{
                float radius=Math.min(Math.min(b.width(),b.height())/2f,dp(checked||pressed?12:8));
                p.setColor(!enabled?outline:checked?accentInk:outline);c.drawCircle(x,y,radius,p);
                if(checked&&enabled){p.setColor(accent);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(dp(2));
                    p.setStrokeCap(Paint.Cap.ROUND);p.setStrokeJoin(Paint.Join.ROUND);
                    Path check=new Path();check.moveTo(x-dp(5),y);check.lineTo(x-dp(1),y+dp(4));check.lineTo(x+dp(6),y-dp(4));c.drawPath(check,p);}
            }
        }
        @Override public void setAlpha(int alpha){p.setAlpha(alpha);invalidateSelf();}
        @Override public void setColorFilter(ColorFilter filter){p.setColorFilter(filter);invalidateSelf();}
        @Override public int getOpacity(){return PixelFormat.TRANSLUCENT;}
    }
    static int paletteColumnsFor(int available,int touch){
        int columns=Math.min(8,Math.max(1,available/Math.max(1,touch)));
        return columns>=4&&columns<8?4:columns;
    }
    private int columnsFor(int px){return paletteColumnsFor(px,dp(48));}
    private void arrangePalette(LinearLayout palette,int columns){
        paletteColumns=columns;
        for(Button chip:swatches)if(chip.getParent() instanceof ViewGroup)((ViewGroup)chip.getParent()).removeView(chip);
        palette.removeAllViews();LinearLayout row=null;
        for(int n=0;n<swatches.length;n++){
            if(n%columns==0){
                row=new LinearLayout(this);row.setGravity(Gravity.CENTER_VERTICAL);
                palette.addView(row,new LinearLayout.LayoutParams(-1,-2));
            }
            FrameLayout cell=new FrameLayout(this);row.addView(cell,new LinearLayout.LayoutParams(0,dp(56),1));
            cell.addView(swatches[n],new FrameLayout.LayoutParams(dp(48),dp(48),Gravity.CENTER));
        }
    }
    /** Swatches represent hue, not the widget's surface brightness. The
     * actual selected light/dark/AMOLED result is always drawn above them. */
    static int swatchFill(Context c,int index){
        switch(index){
            case 0:return 0xffb8c3ff;
            case 1:return 0xffe4e6ff;
            case 2:return 0xffe1e2e8;
            case 3:return 0xffc7c8d0;
            case 4:return 0xff9ef2e6;
            case 5:return 0xffffd9e0;
            case 6:return 0xfff6d9ff;
            case 7:
                if(Build.VERSION.SDK_INT>=31){
                    android.content.res.Configuration light=new android.content.res.Configuration(c.getResources().getConfiguration());
                    light.uiMode=(light.uiMode&~android.content.res.Configuration.UI_MODE_NIGHT_MASK)|android.content.res.Configuration.UI_MODE_NIGHT_NO;
                    return c.createConfigurationContext(light).getColor(android.R.color.system_accent1_100);
                }
                return 0xffc4efd0;
            default:return 0xffe4e6ff;
        }
    }
    private void drawPalette(){
        colorLabel.setText("Цвет · "+THEMES[colorIndex]);
        for(int i=0;i<swatches.length;i++){
            Button b=swatches[i];if(b==null)continue;int pastel=swatchFill(this,i),mark=0xff252735;
            GradientDrawable ball=round(pastel,22);ball.setStroke(dp(i==colorIndex?3:1),i==colorIndex?mark:outline);
            b.setBackground(new RippleDrawable(ColorStateList.valueOf((mark&0xffffff)|0x20000000),new InsetDrawable(ball,dp(4)),null));
            b.setText(i==colorIndex?"✓":"");b.setTextColor(mark);b.setTextSize(17);b.setSelected(i==colorIndex);
        }
    }
    static boolean applies(String kind,String setting){
        switch(setting){
            case "rooms":case "showTimes":case "tomorrowAfter":return "now".equals(kind)||"schedule".equals(kind);
            case "bottomStats":case "countBreaks":return "now".equals(kind);
            case "illustration":case "hidePersonal":return true;
            default:return false;
        }
    }
    static int configuredMotifSelection(JSONObject cfg){
        return Math.max(0,Arrays.asList(MOTIFS).indexOf(motif(cfg)));
    }
    private void syncMotifAvailability(){
        if(motifs==null||motifHint==null||switches[4]==null)return;
        boolean protectedSurface=lock||switches[4].isChecked();
        motifs.setEnabled(!protectedSurface);motifs.setAlpha(protectedSurface?.55f:1f);
        motifHint.setVisibility(protectedSurface?View.VISIBLE:View.GONE);
        motifHint.setText(lock?"На экране блокировки узоры не показываются.":
            "При скрытых личных данных узор не показывается.");
    }
    private void invalidatePreview(){lastPreview="";enqueuePreview();}
    private void planPreviewTick(){
        if(!resumed||preview==null)return;
        long now=System.currentTimeMillis();
        preview.removeCallbacks(clockTick);
        preview.postDelayed(clockTick,Math.max(1,60000-Math.floorMod(now,60000L)));
    }
    private void enqueuePreview(){if(!ready||!resumed||preview==null)return;preview.removeCallbacks(repaint);preview.postOnAnimation(repaint);}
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
        try{
            RemoteViews rv=JournalWidgetRenderV2.preview(this,id,kind,sz[0],sz[1],lock,now,opts);View content=rv.apply(this,preview);
            content.setPivotX(0);content.setPivotY(0);content.setScaleX(scale);content.setScaleY(scale);
            FrameLayout.LayoutParams box=new FrameLayout.LayoutParams(fullW,fullH,Gravity.TOP|Gravity.LEFT);box.leftMargin=(available-scaledW)/2;
            preview.removeAllViews();preview.addView(content,box);
        }catch(RuntimeException failure){
            lastPreview="";preview.removeAllViews();TextView message=text("Не удалось показать предпросмотр",14,400,variant);
            message.setGravity(Gravity.CENTER);message.setPadding(dp(8),dp(8),dp(8),dp(8));
            preview.addView(message,new FrameLayout.LayoutParams(-1,-1)); // Never leave stale private content.
        }
    }
    @Override protected void onResume(){
        super.onResume();if(!ready)return;resumed=true;
        prefs(this).registerOnSharedPreferenceChangeListener(refreshPreview);
        bridge(this).registerOnSharedPreferenceChangeListener(refreshPreview);
        invalidatePreview();planPreviewTick();
    }
    @Override protected void onPause(){
        resumed=false;
        prefs(this).unregisterOnSharedPreferenceChangeListener(refreshPreview);
        bridge(this).unregisterOnSharedPreferenceChangeListener(refreshPreview);
        if(preview!=null){preview.removeCallbacks(clockTick);preview.removeCallbacks(repaint);}
        super.onPause();
    }
    @Override protected void onStop(){if(save!=null)save.jumpDrawablesToCurrentState();super.onStop();}
    @Override public void onDestroy(){ready=false;if(preview!=null){preview.removeCallbacks(repaint);preview.removeCallbacks(clockTick);}super.onDestroy();}
    private int dp(int d){return JournalWidgetRenderV2.ui(this,d);}
    private Spinner spin(String[] labels){
        Spinner v=new Spinner(this,Spinner.MODE_DROPDOWN);
        ArrayAdapter<String> a=new ArrayAdapter<String>(this,android.R.layout.simple_spinner_item,labels){
            @Override public View getView(int pos,View recycled,ViewGroup parent){
                TextView t=text(getItem(pos),16,700,ink);t.setSingleLine(false);t.setPadding(dp(INSET),dp(12),dp(INSET),dp(12));
                t.setCompoundDrawablePadding(dp(8));t.setCompoundDrawablesWithIntrinsicBounds(null,null,new DownArrow(),null);return t;
            }
            @Override public View getDropDownView(int pos,View recycled,ViewGroup parent){
                TextView t=text(getItem(pos),16,400,ink);t.setPadding(dp(INSET),dp(12),dp(INSET),dp(12));t.setMinHeight(dp(48));
                t.setBackground(ripple(pos==v.getSelectedItemPosition()?high:surface,INNER,INNER,INNER,INNER,ink));return t;
            }
        };
        v.setAdapter(a);v.setMinimumHeight(dp(56));v.setPopupBackgroundDrawable(round(page,OUTER));return v;
    }
    /** The Spinner keeps native selection, focus and dropdown; only its arrow matches Journal. */
    private final class DownArrow extends Drawable {
        private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        @Override public int getIntrinsicWidth(){return dp(24);}
        @Override public int getIntrinsicHeight(){return dp(24);}
        @Override public void draw(Canvas canvas){
            android.graphics.Rect b=getBounds();float x=b.exactCenterX(),y=b.exactCenterY(),d=dp(5);
            paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(dp(2));paint.setStrokeCap(Paint.Cap.ROUND);paint.setStrokeJoin(Paint.Join.ROUND);paint.setColor(variant);
            Path path=new Path();path.moveTo(x-d,y-d*.5f);path.lineTo(x,y+d*.5f);path.lineTo(x+d,y-d*.5f);canvas.drawPath(path,paint);
        }
        @Override public void setAlpha(int alpha){paint.setAlpha(alpha);invalidateSelf();}
        @Override public void setColorFilter(ColorFilter filter){paint.setColorFilter(filter);invalidateSelf();}
        @Override public int getOpacity(){return PixelFormat.TRANSLUCENT;}
    }
    private JSONObject draft(){
        JSONObject o=new JSONObject();try{
            o.put("color",COLORS[colorIndex]);for(int n=0;n<SWITCHES.length;n++)o.put(SWITCHES[n],switches[n].isChecked());
            int selected=motifs==null?0:motifs.getSelectedItemPosition();
            String pattern=MOTIFS[Math.max(0,Math.min(MOTIFS.length-1,selected))];
            o.put("motif",pattern);o.put("illustration",!pattern.equals("solid"));
            int d=dates==null?0:dates.getSelectedItemPosition();o.put("scheduleDay",d==2?exact:d==1?"tomorrow":"today");
        }catch(JSONException impossible){throw new AssertionError(impossible);}
        return o;
    }
    @Override public void onSaveInstanceState(Bundle b){if(ready){b.putInt("id",id);b.putInt("size",sizeMode);b.putString("draft",draft().toString());}super.onSaveInstanceState(b);}
}
