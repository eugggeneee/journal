package eugggeneee.journal;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.RemoteViews;
import org.json.JSONObject;
import java.util.*;
import android.util.SizeF;

/** Debug-only native regression for the configuration draft; requires seeded v2 synthetic data. */
final class JournalWidgetDraftProbe {
    private static void must(boolean yes,String why){if(!yes)throw new IllegalStateException(why);}
    private static void noActions(View view){
        must(!view.hasOnClickListeners(),"draft contains a clickable widget action");
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int n=0;n<group.getChildCount();n++)noActions(group.getChildAt(n));}
    }
    private static Bitmap draw(Context c,RemoteViews rv,boolean isDraft){
        FrameLayout host=new FrameLayout(c);View widget=rv.apply(c,host);
        if(isDraft)noActions(widget);else must(widget.hasOnClickListeners(),"final widget has no open action");
        host.addView(widget,new FrameLayout.LayoutParams(-1,-1));int w=Math.round(360*c.getResources().getDisplayMetrics().density);
        int exact=View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY);host.measure(exact,exact);host.layout(0,0,w,w);
        Bitmap b=Bitmap.createBitmap(w,w,Bitmap.Config.ARGB_8888);host.draw(new Canvas(b));return b;
    }
    /** Native framework probe for detached/disabled state, ripple propagation and exact endpoint geometry. */
    private static void saveSurface(Context c){
        android.widget.Button b=new android.widget.Button(c);
        JournalSaveSurfaceV2 bg=new JournalSaveSurfaceV2(b,0xff445577,0xff111122,100,16,28);
        b.setBackground(new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x22000000),bg,null));
        b.layout(0,0,320,56);b.getBackground().setBounds(0,0,320,56);
        b.setEnabled(true);b.getBackground().setState(b.getDrawableState());b.jumpDrawablesToCurrentState();
        must(bg.getCornerRadius()==28f,"resting pill radius");
        b.setPressed(true);b.getBackground().setState(b.getDrawableState());
        must(bg.getCornerRadius()==16f,"detached button should settle immediately");
        b.setEnabled(false);b.getBackground().setState(b.getDrawableState());b.jumpDrawablesToCurrentState();
        must(bg.getCornerRadius()==28f&&bg.getColor().getDefaultColor()==0xff111122,"disabled save color/radius");
        must(b.getWidth()==320&&b.getHeight()==56,"save target shifted");
    }
    static String run(Context c,int instance,long time)throws Exception {
        saveSurface(c);
        android.content.res.Configuration light=new android.content.res.Configuration(c.getResources().getConfiguration());
        light.uiMode=(light.uiMode&~android.content.res.Configuration.UI_MODE_NIGHT_MASK)|android.content.res.Configuration.UI_MODE_NIGHT_NO;
        android.content.res.Configuration dark=new android.content.res.Configuration(light);
        dark.uiMode=(dark.uiMode&~android.content.res.Configuration.UI_MODE_NIGHT_MASK)|android.content.res.Configuration.UI_MODE_NIGHT_YES;
        Context day=c.createConfigurationContext(light),night=c.createConfigurationContext(dark);
        int[] dayColor=JournalWidgetRenderV2.palette(day,"materialYou"),nightColor=JournalWidgetRenderV2.palette(night,"materialYou");
        if(android.os.Build.VERSION.SDK_INT>=31){
            must(dayColor[0]!=nightColor[0]&&JournalDayRailV2.luminance(dayColor[0])>JournalDayRailV2.luminance(dayColor[1])
                &&JournalDayRailV2.luminance(nightColor[0])<JournalDayRailV2.luminance(nightColor[1]),"system Material You must follow day/night");
        }
        for(int i=0;i<JournalWidgetStoreV2.COLORS.length;i++){
            int pastel=JournalWidgetConfigureV2.swatchFill(day,i);
            must(pastel==JournalWidgetConfigureV2.swatchFill(night,i)&&JournalDayRailV2.luminance(pastel)>=.45,
                "theme swatch remains pale, independent of editor mode: "+i);
        }
        ArrayList<SizeF> canon=new ArrayList<>();for(int[] family:JournalWidgetConfigureV2.SIZES)canon.add(new SizeF(family[0],family[1]));
        ArrayList<SizeF> crowded=new ArrayList<>(canon);for(int i=1;i<=38;i++)crowded.add(new SizeF(100+i*9,85+i*3));
        crowded.add(null);crowded.add(new SizeF(0,0));crowded.add(canon.get(0));
        List<SizeF> selected=JournalWidgetV2Provider.responsiveSizes(crowded);Collections.reverse(crowded);
        must(selected.size()==16&&selected.containsAll(canon)&&selected.equals(JournalWidgetV2Provider.responsiveSizes(crowded)),"responsive size selection");
        must(JournalWidgetV2Provider.responsiveSizes(canon).size()==7,"lost canonical host size");
        org.json.JSONObject saved=JournalWidgetStoreV2.options(c,instance);
        Map<String,?> before=JournalWidgetStoreV2.prefs(c).getAll();
        JSONObject change=new JSONObject(saved.toString()).put("color","teal".equals(saved.optString("color"))?"rose":"teal").put("bottomStats",false).put("rooms",false).put("motif","solid");
        // An existing disabled selector must remember its configured option,
        // even on an unknown/keyguard host. Privacy removes only the paint.
        JSONObject choice=new JSONObject(saved.toString()).put("motif","10").put("hidePersonal",false);
        JSONObject plain=new JSONObject(choice.toString()).put("motif","solid");
        must(JournalWidgetStoreV2.MOTIFS[JournalWidgetConfigureV2.configuredMotifSelection(choice)].equals("10"),
                "protected editor lost the stored motif choice");
        must(JournalWidgetStoreV2.MOTIFS[JournalWidgetConfigureV2.configuredMotifSelection(
                new JSONObject().put("illustration",false))].equals("solid"),"legacy solid editor choice changed");

        Bitmap base=null,reference=null,changed=null,protectedChoice=null,protectedPlain=null;
        try {
            base=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,false,time,saved),true);
            reference=draw(c,JournalWidgetRenderV2.render(c,instance,"now",360,360,false,time),false);
            changed=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,false,time,change),true);
            must(base.sameAs(reference),"draft differs from its production widget");must(!changed.sameAs(reference),"new settings do not change preview");
            // Real protected preview pixels must not carry the selected art.
            protectedChoice=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,true,time,choice),true);
            protectedPlain=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,true,time,plain),true);
            must(protectedChoice.sameAs(protectedPlain),"configured motif painted on protected host");
            must(JournalWidgetStoreV2.motif(choice).equals("10"),"privacy should suppress paint, not overwrite the choice");
            must(before.equals(JournalWidgetStoreV2.prefs(c).getAll()),"draft mutated saved instance/snapshot");
            return "Actual RemoteViews: saved preview equals live widget pixels; draft changes pixels, has no clickable children, does not mutate appWidgetId preferences.";
        }finally{if(base!=null)base.recycle();if(reference!=null)reference.recycle();if(changed!=null)changed.recycle();if(protectedChoice!=null)protectedChoice.recycle();if(protectedPlain!=null)protectedPlain.recycle();}
    }
}
