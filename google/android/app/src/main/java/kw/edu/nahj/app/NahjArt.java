package kw.edu.nahj.app;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;

/**
 * NAHJ's marks, as apple/ios/App/Shared/NahjGlanceArt.swift draws them: the seal hovering over its empty imprint, the route
 * of stations, and the governance ring. No logo, no image file. Masks only: the layout tints them, so day and night follow
 * the launcher.
 */
final class NahjArt {
    private NahjArt() {}

    private static float density(Context context) {
        // Capped: a widget's pictures travel between processes.
        return Math.min(context.getResources().getDisplayMetrics().density, 2f);
    }

    private static Paint pen(float width, int alpha) {
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setColor(0xFFFFFFFF);
        paint.setAlpha(alpha);
        paint.setStrokeWidth(width);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
        paint.setStyle(width > 0 ? Paint.Style.STROKE : Paint.Style.FILL);
        return paint;
    }

    private static Bitmap canvas(Context context, int widthDp, int heightDp) {
        float d = density(context);
        return Bitmap.createBitmap(Math.max(1, (int) (widthDp * d)), Math.max(1, (int) (heightDp * d)), Bitmap.Config.ARGB_8888);
    }

    private static final int SEAL_DP = 100;

    /** The notched stamp, tilted while something waits, over its dashed imprint; at rest with a tick. */
    static Bitmap seal(Context context, int count, int risk) {
        Bitmap out = canvas(context, SEAL_DP, SEAL_DP);
        Canvas canvas = new Canvas(out);
        float s = out.getWidth(), cx = s / 2, cy = s * 0.45f, r = s * 0.42f;
        Paint imprint = pen(s * 0.014f, 200);
        if (count > 0) imprint.setPathEffect(new android.graphics.DashPathEffect(new float[] {s * 0.03f, s * 0.03f}, 0));
        canvas.drawOval(new RectF(s * 0.18f, s * 0.87f, s * 0.82f, s * 0.97f), imprint);
        canvas.save();
        if (count > 0) canvas.rotate(-7, cx, cy);
        Path rim = new Path();
        for (int i = 0; i < 40; i++) {
            double a = i / 40d * 2 * Math.PI;
            float q = i % 2 == 0 ? r : r * 0.9f;
            float x = cx + (float) (q * Math.cos(a)), y = cy + (float) (q * Math.sin(a));
            if (i == 0) rim.moveTo(x, y);
            else rim.lineTo(x, y);
        }
        rim.close();
        canvas.drawPath(rim, pen(0, 40));
        canvas.drawPath(rim, pen(s * 0.022f, 255));
        canvas.drawCircle(cx, cy, r - s * 0.12f, pen(s * 0.01f, 180));
        if (count >= 1 && risk >= 2) canvas.drawCircle(cx, cy, r - s * 0.17f, pen(s * 0.02f, 255));
        if (count == 0) {
            Path tick = new Path();
            tick.moveTo(cx - s * 0.14f, cy);
            tick.lineTo(cx - s * 0.03f, cy + s * 0.11f);
            tick.lineTo(cx + s * 0.16f, cy - s * 0.11f);
            canvas.drawPath(tick, pen(s * 0.06f, 255));
        }
        canvas.restore();
        return out;
    }

    /** The number inside the seal, on its own layer: it is ink, whatever colour the seal is. */
    static Bitmap count(Context context, int count) {
        Bitmap out = canvas(context, SEAL_DP, SEAL_DP);
        if (count <= 0) return out;
        float s = out.getWidth();
        String text = count > 99 ? "99+" : String.valueOf(count);
        Paint paint = pen(0, 255);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setTextSize(s * (count > 99 ? 0.24f : count > 9 ? 0.32f : 0.42f));
        new Canvas(out).drawText(text, s / 2, s * 0.45f - (paint.ascent() + paint.descent()) / 2, paint);
        return out;
    }

    private static float[] station(int i, float width, float height, float d, boolean rightToLeft) {
        float x = 11 * d + (width - 22 * d) / 6 * i;
        return new float[] {rightToLeft ? width - x : x, height / 2 + (float) Math.sin(i * 1.1) * height * 0.22f};
    }

    /** The line and the small stations (accent); {@code head} draws only the big next one, which turns rose when urgent. */
    static Bitmap route(Context context, int widthDp, int heightDp, int open, boolean rightToLeft, boolean head) {
        float d = density(context);
        Bitmap out = canvas(context, widthDp, heightDp);
        Canvas canvas = new Canvas(out);
        float w = out.getWidth(), h = out.getHeight();
        int beads = Math.min(Math.max(open, 0), 6);
        if (head) {
            if (beads > 0) {
                float[] p = station(0, w, h, d, rightToLeft);
                canvas.drawCircle(p[0], p[1], 8 * d, pen(0, 255));
                canvas.drawCircle(p[0], p[1], 10.5f * d, pen(1.5f * d, 255));
            }
            return out;
        }
        Path line = new Path();
        for (int i = 0; i <= 6; i++) {
            float[] p = station(i, w, h, d, rightToLeft);
            if (i == 0) line.moveTo(p[0], p[1]);
            else line.lineTo(p[0], p[1]);
        }
        Paint track = pen(2 * d, 100);
        if (beads == 0) track.setPathEffect(new android.graphics.DashPathEffect(new float[] {3 * d, 6 * d}, 0));
        canvas.drawPath(line, track);
        for (int i = 1; i < beads; i++) {
            float[] p = station(i, w, h, d, rightToLeft);
            canvas.drawCircle(p[0], p[1], 3.5f * d, pen(0, 220));
        }
        return out;
    }

    /** The part of the ring a layer draws: running arcs, stopped arcs, or the whole barred ring of an emergency stop. */
    enum Arcs { RUNNING, STOPPED, PAUSED }

    static Bitmap ring(Context context, int running, int stopped, Arcs part) {
        float d = density(context);
        Bitmap out = canvas(context, SEAL_DP, SEAL_DP);
        Canvas canvas = new Canvas(out);
        float c = out.getWidth() / 2f, radius = c - 6 * d;
        RectF box = new RectF(c - radius, c - radius, c + radius, c + radius);
        int total = running + stopped, shown = Math.min(Math.max(total, 1), 14);
        int hollow = total == 0 ? 0 : Math.min(shown, Math.max(stopped > 0 ? 1 : 0, Math.round((float) stopped / total * shown)));
        float span = 360f / shown, gap = shown == 1 ? 0 : Math.min(14, span * 0.3f);
        for (int i = 0; i < shown; i++) {
            float from = -90 + span * i + gap / 2, sweep = span - gap;
            if (part == Arcs.PAUSED) {
                canvas.drawArc(box, from, sweep, false, pen(7 * d, 255));
            } else if (total == 0 || i >= shown - hollow) {
                Paint dashed = pen(2.5f * d, 255);
                dashed.setPathEffect(new android.graphics.DashPathEffect(new float[] {2 * d, 5 * d}, 0));
                if (part == Arcs.STOPPED) canvas.drawArc(box, from, sweep, false, dashed);
            } else if (part == Arcs.RUNNING) {
                canvas.drawArc(box, from, sweep, false, pen(7 * d, 255));
            }
        }
        // The sign in the middle belongs to the layer whose colour it takes.
        float u = out.getWidth() / 100f;
        if (part == Arcs.PAUSED) {
            canvas.drawLine(42 * u, 37 * u, 42 * u, 63 * u, pen(8 * u, 255));
            canvas.drawLine(58 * u, 37 * u, 58 * u, 63 * u, pen(8 * u, 255));
        } else if (part == Arcs.STOPPED && stopped > 0) {
            canvas.drawLine(c, 35 * u, c, 53 * u, pen(8 * u, 255));
            canvas.drawCircle(c, 66 * u, 4.5f * u, pen(0, 255));
        } else if (part == Arcs.RUNNING && stopped == 0) {
            Path mark = new Path();
            if (running > 0) {
                mark.moveTo(35 * u, 51 * u);
                mark.lineTo(46 * u, 62 * u);
                mark.lineTo(66 * u, 39 * u);
            } else {
                mark.moveTo(38 * u, c);
                mark.lineTo(62 * u, c);
            }
            canvas.drawPath(mark, pen(8 * u, 255));
        }
        return out;
    }
}
