package io.github.kevin_the_llm.kevintasks

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context

/**
 * About every 15 minutes, asks home what changed. That is how a phone whose app is
 * closed hears of a task from another device. Dart does the work (lib/ui/app.dart).
 */
class SyncJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        TasksEngine.get(this)
        TasksEngine.bridge.sync { jobFinished(params, false) }
        return true
    }

    /** Android took the network or the time away. True asks for another try. */
    override fun onStopJob(params: JobParameters): Boolean = true

    companion object {
        private const val ID = 1

        /** The shortest that Android allows. Kevin can make a task that is due soon. */
        private const val INTERVAL_MILLIS = 15 * 60 * 1000L

        /**
         * Starts the job, unless it is there already. It outlives a restart, and an
         * update of the app, so one with an older interval is replaced.
         */
        fun start(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(ID)?.intervalMillis == INTERVAL_MILLIS) return
            val job = JobInfo.Builder(ID, ComponentName(context, SyncJob::class.java))
                .setPeriodic(INTERVAL_MILLIS)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build()
            scheduler.schedule(job)
        }

        fun stop(context: Context) = context.getSystemService(JobScheduler::class.java).cancel(ID)
    }
}
