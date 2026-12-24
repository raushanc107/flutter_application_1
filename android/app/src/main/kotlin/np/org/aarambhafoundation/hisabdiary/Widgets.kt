package np.org.aarambhafoundation.hisabdiary

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * A home screen widget. The app works out every figure and word for the coming
 * days; these only put today's on the screen.
 */
abstract class HisabWidget(private val layout: Int) : AppWidgetProvider() {
    abstract fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject)

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context))
    }

    private fun views(context: Context): RemoteViews {
        val raw = context.getSharedPreferences(STORE, Context.MODE_PRIVATE).getString("data", null)
        if (raw == null) {
            return RemoteViews(context.packageName, R.layout.widget_empty).apply {
                opens(context, android.R.id.background, "home")
            }
        }
        val data = JSONObject(raw)
        val days = data.getJSONArray("days")
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        var day = days.getJSONObject(0)
        for (i in 0 until days.length()) {
            if (days.getJSONObject(i).getString("day") <= today) day = days.getJSONObject(i)
        }
        return RemoteViews(context.packageName, layout).apply { bind(context, day, data.getJSONObject("labels")) }
    }

    companion object {
        const val LINK = "widget_link"
        private const val STORE = "hisab_widgets"

        private val kinds = listOf(
            BalanceWidget::class.java, DueWidget::class.java, InterestWidget::class.java,
            AttentionWidget::class.java, UpcomingWidget::class.java, OverviewWidget::class.java,
            StripWidget::class.java,
        )

        fun save(context: Context, data: String) {
            context.getSharedPreferences(STORE, Context.MODE_PRIVATE).edit().putString("data", data).apply()
            val manager = AppWidgetManager.getInstance(context)
            for (kind in kinds) {
                val ids = manager.getAppWidgetIds(ComponentName(context, kind))
                if (ids.isNotEmpty()) kind.getDeclaredConstructor().newInstance().onUpdate(context, manager, ids)
            }
        }
    }
}

private fun RemoteViews.opens(context: Context, view: Int, link: String) {
    val intent = Intent(context, MainActivity::class.java)
        .setAction("widget:$link")
        .putExtra(HisabWidget.LINK, link)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    setOnClickPendingIntent(
        view,
        PendingIntent.getActivity(
            context, link.hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        ),
    )
}

/**
 * Sets a colour that follows light and dark mode. Before Android 12 only the
 * colour of the moment can be given.
 */
private fun RemoteViews.colour(context: Context, view: Int, colour: Int) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setColor(view, "setTextColor", colour)
    } else {
        setTextColor(view, context.getColor(colour))
    }
}

private fun RemoteViews.show(view: Int, visible: Boolean) =
    setViewVisibility(view, if (visible) View.VISIBLE else View.GONE)

private fun RemoteViews.text(view: Int, from: JSONObject, key: String) =
    setTextViewText(view, from.getString(key))

/** Green or red for money, as the net balance goes. */
private fun RemoteViews.tone(context: Context, view: Int, sign: Int) =
    colour(context, view, if (sign > 0) R.color.w_get else if (sign < 0) R.color.w_give else R.color.w_mute)

private class Row(val box: Int, val name: Int, val sub: Int, val amount: Int)

private val dueRows = listOf(
    Row(R.id.due0, R.id.due0_name, R.id.due0_sub, R.id.due0_amount),
    Row(R.id.due1, R.id.due1_name, R.id.due1_sub, R.id.due1_amount),
    Row(R.id.due2, R.id.due2_name, R.id.due2_sub, R.id.due2_amount),
)

private val nextRows = listOf(
    Row(R.id.next0, R.id.next0_name, R.id.next0_sub, R.id.next0_amount),
    Row(R.id.next1, R.id.next1_name, R.id.next1_sub, R.id.next1_amount),
    Row(R.id.next2, R.id.next2_name, R.id.next2_sub, R.id.next2_amount),
)

private fun RemoteViews.rows(context: Context, rows: List<Row>, day: JSONObject, key: String, most: Int = 3) {
    val list = day.getJSONArray(key)
    rows.forEachIndexed { i, row ->
        val there = i < list.length() && i < most
        show(row.box, there)
        if (!there) return@forEachIndexed
        val item = list.getJSONObject(i)
        text(row.name, item, "name")
        text(row.sub, item, "sub")
        colour(context, row.sub, if (key == "due") R.color.w_warn else R.color.w_mute)
        text(row.amount, item, "amount")
        colour(context, row.amount, if (item.getBoolean("collect")) R.color.w_get else R.color.w_give)
        opens(context, row.box, item.getString("link"))
    }
}

private fun RemoteViews.calm(day: JSONObject, labels: JSONObject) {
    val nothing = day.getInt("count") == 0
    show(R.id.busy, !nothing)
    show(R.id.calm, nothing)
    text(R.id.calm_text, labels, "nothingToday")
    text(R.id.calm_next, day, "nextLine")
}

private fun RemoteViews.net(context: Context, day: JSONObject, labels: JSONObject) {
    text(R.id.net_label, day, "netLabel")
    text(R.id.net, day, "net")
    tone(context, R.id.net, day.getInt("netSign"))
    text(R.id.get_label, labels, "get")
    text(R.id.get, day, "get")
    text(R.id.give_label, labels, "give")
    text(R.id.give, day, "give")
}

class BalanceWidget : HisabWidget(R.layout.widget_balance) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, labels, "app")
        text(R.id.get_label, labels, "willGet")
        text(R.id.get, day, "get")
        text(R.id.give_label, labels, "willGive")
        text(R.id.give, day, "give")
        opens(context, android.R.id.background, "home")
    }
}

class DueWidget : HisabWidget(R.layout.widget_due) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, labels, if (day.getInt("count") == 0) "due" else "dueNow")
        setTextViewText(R.id.count, day.getInt("count").toString())
        text(R.id.count_label, labels, "needAttention")
        show(R.id.collect_row, day.getBoolean("hasCollect"))
        text(R.id.collect_label, labels, "collect")
        text(R.id.collect, day, "collect")
        show(R.id.pay_row, day.getBoolean("hasPay"))
        text(R.id.pay_label, labels, "pay")
        text(R.id.pay, day, "pay")
        calm(day, labels)
        opens(context, android.R.id.background, "attention")
    }
}

class InterestWidget : HisabWidget(R.layout.widget_interest) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, day, "month")
        text(R.id.earned_label, labels, "earned")
        text(R.id.earned, day, "earned")
        setProgressBar(R.id.progress, 100, day.getInt("progress"), false)
        text(R.id.earned_of, day, "earnedOf")
        opens(context, android.R.id.background, "reports")
    }
}

class AttentionWidget : HisabWidget(R.layout.widget_attention) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, labels, "app")
        val more = day.getInt("count") - 3
        setTextViewText(R.id.corner, if (more > 0) "+$more · ${day.getString("date")}" else day.getString("date"))
        net(context, day, labels)
        rows(context, dueRows, day, "due")
        calm(day, labels)
        opens(context, android.R.id.background, "home")
    }
}

class UpcomingWidget : HisabWidget(R.layout.widget_upcoming) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, labels, "comingUp")
        text(R.id.corner, labels, "range")
        rows(context, nextRows, day, "next")
        show(R.id.none, day.getJSONArray("next").length() == 0)
        text(R.id.none, labels, "noDates")
        opens(context, android.R.id.background, "home")
    }
}

class OverviewWidget : HisabWidget(R.layout.widget_overview) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        text(R.id.title, labels, "app")
        text(R.id.corner, day, "date")
        net(context, day, labels)
        val calm = day.getInt("count") == 0
        text(R.id.due_title, labels, "needsAttention")
        rows(context, dueRows, day, "due")
        show(R.id.nothing, calm)
        setTextViewText(R.id.nothing, "✓ " + labels.getString("nothingToday"))
        text(R.id.next_title, labels, "comingUp")
        show(R.id.next_title, day.getJSONArray("next").length() > 0)
        rows(context, nextRows, day, "next", if (calm) 3 else 2)
        text(R.id.earned_label, labels, "interestTill")
        text(R.id.earned, day, "earnedBoth")
        opens(context, android.R.id.background, "home")
    }
}

class StripWidget : HisabWidget(R.layout.widget_strip) {
    override fun RemoteViews.bind(context: Context, day: JSONObject, labels: JSONObject) {
        val count = day.getInt("count")
        text(R.id.get_label, labels, "willGet")
        text(R.id.get, day, "get")
        text(R.id.due_label, labels, if (count == 0) "due" else "dueNow")
        setTextViewText(R.id.count, if (count == 0) "✓" else count.toString())
        colour(context, R.id.count, if (count == 0) R.color.w_get else R.color.w_warn)
        opens(context, android.R.id.background, "home")
        opens(context, R.id.count, "attention")
        opens(context, R.id.add, "add")
    }
}
