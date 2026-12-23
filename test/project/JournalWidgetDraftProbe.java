package eugggeneee.journal;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.RemoteViews;
import org.json.JSONObject;
import java.util.Map;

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
    static String run(Context c,int instance,long time)throws Exception {
        org.json.JSONObject saved=JournalWidgetStoreV2.options(c,instance);
        Map<String,?> before=JournalWidgetStoreV2.prefs(c).getAll();
        JSONObject change=new JSONObject(saved.toString()).put("color","teal".equals(saved.optString("color"))?"rose":"teal").put("bottomStats",false).put("rooms",false).put("illustration",false);
        Bitmap base=null,reference=null,changed=null;
        try {
            base=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,false,time,saved),true);
            reference=draw(c,JournalWidgetRenderV2.render(c,instance,"now",360,360,false,time),false);
            changed=draw(c,JournalWidgetRenderV2.preview(c,instance,"now",360,360,false,time,change),true);
            must(base.sameAs(reference),"draft differs from its production widget");must(!changed.sameAs(reference),"new settings do not change preview");
            must(before.equals(JournalWidgetStoreV2.prefs(c).getAll()),"draft mutated saved instance/snapshot");
            return "Actual RemoteViews: saved preview equals live widget pixels; draft changes pixels, has no clickable children, does not mutate appWidgetId preferences.";
        }finally{if(base!=null)base.recycle();if(reference!=null)reference.recycle();if(changed!=null)changed.recycle();}
    }
}
