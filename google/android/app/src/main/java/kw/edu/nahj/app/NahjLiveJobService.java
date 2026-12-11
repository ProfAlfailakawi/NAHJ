package kw.edu.nahj.app;

import android.app.job.JobParameters;
import android.app.job.JobService;

/** The periodic re-read while the approvals notification is up. */
public class NahjLiveJobService extends JobService {

    @Override
    public boolean onStartJob(JobParameters params) {
        new Thread(() -> {
            NahjLiveNotice.refresh(getApplicationContext());
            jobFinished(params, false);
        }).start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }
}
