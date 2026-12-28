package eugggeneee.journal;
import android.content.*;
public final class JournalWidgetEventsV2 extends BroadcastReceiver {
  @Override public void onReceive(Context c,Intent i){Context app=c.getApplicationContext();PendingResult pending=goAsync();JournalWidgetV2Provider.EXEC.execute(()->{try{
    if(JournalWidgetLiveV2.STOP.equals(i.getAction()))JournalWidgetLiveV2.stopIfToken(app,i.getStringExtra(JournalWidgetLiveV2.TOKEN));
    JournalWidgetV2Provider.all(app);
  }finally{pending.finish();}});}
}
