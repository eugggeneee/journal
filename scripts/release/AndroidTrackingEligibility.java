package eugggeneee.journal;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/** Never installed outside the disposable debug build. Neither shape is posted. */
public final class AndroidTrackingEligibility {
    @SuppressWarnings("deprecation") // These exact public fields prove no RemoteViews are present.
    static Map<String,Object> inspect(Context c, Map<?,?> raw) throws PackageManager.NameNotFoundException {
        long now = System.currentTimeMillis();
        LessonWindow window = LessonWindow.read(raw, now);
        if (window == null || Build.VERSION.SDK_INT < 36) throw new IllegalStateException("Probe window or API unavailable");
        NotificationManager manager = c.getSystemService(NotificationManager.class);
        String channelId = "journal.tracked-lesson.v2";
        manager.createNotificationChannel(new NotificationChannel(channelId,"Отслеживание текущей пары",NotificationManager.IMPORTANCE_LOW));
        NotificationChannel channel = manager.getNotificationChannel(channelId);
        String[] permissions = c.getPackageManager().getPackageInfo(c.getPackageName(), PackageManager.GET_PERMISSIONS).requestedPermissions;
        boolean declared=permissions!=null && Arrays.asList(permissions).contains("android.permission.POST_PROMOTED_NOTIFICATIONS");
        boolean ordinary=c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED;
        boolean enabled=manager.areNotificationsEnabled(), promoted=manager.canPostPromotedNotifications();
        Notification shape=LessonTracking.notification(c,window,"native-gate-unposted",now);
        boolean eligible=shape.hasPromotableCharacteristics();
        SimpleDateFormat time=new SimpleDateFormat("HH:mm",Locale.ROOT);
        time.setTimeZone(TimeZone.getTimeZone("Europe/Minsk"));
        boolean modern=(shape.flags&Notification.FLAG_ONGOING_EVENT)!=0 && (shape.flags&Notification.FLAG_GROUP_SUMMARY)==0 &&
            shape.getSmallIcon()!=null && shape.extras.getBoolean("android.requestPromotedOngoing") &&
            !shape.extras.getBoolean(Notification.EXTRA_COLORIZED) && shape.extras.getString(Notification.EXTRA_TEMPLATE,"").isEmpty() &&
            shape.contentView==null && shape.bigContentView==null && shape.headsUpContentView==null &&
            shape.visibility==Notification.VISIBILITY_PUBLIC && shape.when==window.segmentEnd &&
            shape.getTimeoutAfter()==window.deadline-now && shape.extras.getBoolean("android.showChronometer") &&
            shape.extras.getBoolean("android.chronometerCountDown") && shape.actions!=null && shape.actions.length==1 &&
            ("Идёт "+window.number+"-я пара").contentEquals(shape.extras.getCharSequence(Notification.EXTRA_TITLE)) &&
            ("До звонка в "+time.format(new Date(window.segmentEnd))).contentEquals(shape.extras.getCharSequence(Notification.EXTRA_TEXT)) &&
            shape.extras.getLong("journal.live.deadline",-1)==window.deadline;
        // Independent legacy policy positive control, same exact builder except
        // colorization. It is never posted and never changes production shape.
        Notification legacy=Notification.Builder.recoverBuilder(c,LessonTracking.notification(c,window,"native-gate-legacy-unposted",now)).setColorized(true).build();
        boolean legacyEligible=legacy.hasPromotableCharacteristics();
        boolean distinct=legacy.extras.getBoolean(Notification.EXTRA_COLORIZED) && !shape.extras.getBoolean(Notification.EXTRA_COLORIZED);
        Map<String,Object> result=new HashMap<>();
        result.put("sdk",Build.VERSION.SDK_INT); result.put("buildId",Build.ID);
        result.put("manifestPromotion",declared); result.put("ordinaryPermission",ordinary);
        result.put("ordinaryEnabled",enabled); result.put("channelImportance",channel==null?0:channel.getImportance());
        result.put("promotionPermission",promoted); result.put("modernFields",modern);
        result.put("eligibleShape",eligible); result.put("productionEligibility",LessonTracking.promotable(shape));
        result.put("productionPermission",LessonTracking.permissions(c));
        result.put("legacyEligible",legacyEligible); result.put("distinctControl",distinct);
        return result;
    }
}
