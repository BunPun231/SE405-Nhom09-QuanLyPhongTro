package com.example.room_rental_mobile

import android.app.Activity
import android.app.Application
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets

/**
 * Từ Android 15 app bị bắt vẽ tràn dưới thanh trạng thái, mà màn cắt ảnh (uCrop) không chừa chỗ
 * nên nút thoát và nút xong bị che. Chừa chỗ giúp nó; không đụng tới việc cắt ảnh.
 */
class RentalApp : Application(), Application.ActivityLifecycleCallbacks {
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) registerActivityLifecycleCallbacks(this)
    }

    // Sau onCreate mới có thanh công cụ của màn cắt ảnh.
    override fun onActivityPostCreated(activity: Activity, savedInstanceState: Bundle?) {
        if (activity.javaClass.name != "com.yalantis.ucrop.UCropActivity") return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return
        val content = activity.findViewById<View>(android.R.id.content) ?: return
        val toolbar = activity.findViewById<View>(activity.resources.getIdentifier("toolbar", "id", activity.packageName))
            ?: return
        val barHeight = toolbar.layoutParams.height
        content.setOnApplyWindowInsetsListener { view, insets ->
            val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
            view.setPadding(bars.left, 0, bars.right, bars.bottom)
            // Thanh công cụ cao thêm đúng bằng thanh trạng thái, để nền xanh phủ cả phần trên.
            toolbar.setPadding(toolbar.paddingLeft, bars.top, toolbar.paddingRight, toolbar.paddingBottom)
            if (barHeight > 0) {
                toolbar.layoutParams = toolbar.layoutParams.apply { height = barHeight + bars.top }
            }
            WindowInsets.CONSUMED
        }
        content.requestApplyInsets()
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
    override fun onActivityStarted(activity: Activity) {}
    override fun onActivityResumed(activity: Activity) {}
    override fun onActivityPaused(activity: Activity) {}
    override fun onActivityStopped(activity: Activity) {}
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
    override fun onActivityDestroyed(activity: Activity) {}
}
