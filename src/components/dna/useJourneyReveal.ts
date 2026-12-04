/*
 * Journey reveal — plays a stepper's intro ONCE when it scrolls into view.
 *
 * Truth rule: the steps' real `state` is never changed by this hook. It only
 * says how many of the already-true lit stations (`target`) are shown so far;
 * the rest are drawn as pending until their turn. Once the intro ends (or when
 * it cannot / should not run) `lit` is null and the real states are rendered.
 */
import * as React from 'react';

/** Entities whose intro already played in this tab: a remount must not replay it. */
const played = new Set<string>();

const STORE = 'nahj:journey-played';

function wasPlayed(key: string | undefined): boolean {
  if (!key) return false;
  if (played.has(key)) return true;
  try {
    const raw = window.sessionStorage.getItem(STORE);
    if (raw && (JSON.parse(raw) as string[]).includes(key)) {
      played.add(key);
      return true;
    }
  } catch {
    /* storage may be blocked: the in-memory set still applies */
  }
  return false;
}

function remember(key: string | undefined) {
  if (!key) return;
  played.add(key);
  try {
    window.sessionStorage.setItem(STORE, JSON.stringify([...played].slice(-200)));
  } catch {
    /* ignore */
  }
}

/** ~4s in total whatever the station count, between 350ms and 750ms a station. */
export const journeyStepMs = (count: number) => Math.min(750, Math.max(350, Math.round(4000 / Math.max(1, count))));

export interface JourneyRevealOptions {
  /** How many stations are really lit (index of the last done/current step + 1). */
  target: number;
  /** Total station count (only used to derive the pace). */
  count: number;
  stepMs?: number;
  threshold?: number;
  enabled?: boolean;
  /** Wait (stay at 0 lit) until the host says it is ready, e.g. while a panel is still loading. */
  hold?: boolean;
  /** Same key => the intro is not replayed for that entity during this tab session. */
  playKey?: string;
  /** Keep the last station's one-shot halo alive this long before settling (0 = settle on the next beat). */
  settleMs?: number;
  /** Called when this stepper is finished with its intro, or has none to play (so another one can start). */
  onDone?: () => void;
}

export function useJourneyReveal<T extends HTMLElement = HTMLOListElement>({
  target,
  count,
  stepMs,
  threshold = 0.5,
  enabled = true,
  hold = false,
  playKey,
  settleMs = 0,
  onDone,
}: JourneyRevealOptions) {
  const ref = React.useRef<T>(null);
  const [lit, setLit] = React.useState<number | null>(null);
  const targetRef = React.useRef(target);
  targetRef.current = target;
  const doneRef = React.useRef(onDone);
  doneRef.current = onDone;
  const armedFor = React.useRef<string | null>(null);
  const hasTarget = target > 0;
  const pace = stepMs ?? journeyStepMs(count);

  React.useLayoutEffect(() => {
    setLit(null);
    const node = ref.current;
    /* لا يُعيد شيئاً: قيمةٌ تُعاد من التأثير يعدّها React دالة تنظيف ويستدعيها عند المغادرة. */
    const skip = () => { doneRef.current?.(); };
    if (!enabled || !node || typeof IntersectionObserver === 'undefined') return skip();
    if (typeof window.matchMedia === 'function' && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return skip();
    if (wasPlayed(playKey)) return skip();
    // Nothing is lit yet (data still loading): do not arm, and do not spend the play. The effect runs again
    // when the first real station appears (hasTarget is a dependency).
    if (!hasTarget) return skip();
    // Play once per mount / key, whatever re-runs the effect (hold released, data refreshed).
    const token = playKey ?? '';
    if (armedFor.current === token) return;
    // An element that cannot be measured, or one taller than the viewport, would never reach a fixed ratio:
    // never hide the real state behind an unreachable threshold.
    const box = node.getBoundingClientRect();
    if (!box.height || !box.width) return skip();
    const reachable = Math.max(0.05, Math.min(threshold, (0.9 * window.innerHeight) / box.height));

    let timer: ReturnType<typeof setTimeout> | undefined;
    let done = false;
    setLit(0);
    if (hold) {
      // Waiting for another stepper: stay unlit, but never for ever (e.g. it is scrolled out of view).
      const giveUp = setTimeout(() => {
        armedFor.current = token;
        setLit(null);
      }, 8000);
      return () => clearTimeout(giveUp);
    }
    armedFor.current = token;
    let ended = false;
    const tick = (n: number) => {
      // The real stage may have been reached (or lost) while we were playing: never overshoot it.
      // `target` is re-read on every tick, so a stage that moves mid-intro is followed and the ticker always
      // ends in the settle below; it is only stopped by the effect cleanup, which settles as well.
      const max = targetRef.current;
      if (n > max) {
        if (!ended) {
          // The ticks are over: let the next stepper start and remember the play, but keep the last station's
          // one-shot halo (1.7s from its lighting) running to its end before handing back to the static ring.
          ended = true;
          remember(playKey);
          doneRef.current?.();
          const rest = Math.max(0, settleMs - pace);
          if (rest > 0) {
            timer = setTimeout(() => tick(n), rest);
            return;
          }
        }
        setLit(null);
        done = true;
        return;
      }
      setLit(n);
      timer = setTimeout(() => tick(n + 1), pace);
    };
    const io = new IntersectionObserver(
      entries => {
        // isIntersecting is true with a single pixel visible: require the real (attainable) ratio.
        if (!entries.some(e => e.isIntersecting && e.intersectionRatio >= reachable - 0.01)) return;
        io.disconnect();
        timer = setTimeout(() => tick(1), 250);
      },
      { threshold: reachable },
    );
    io.observe(node);
    return () => {
      io.disconnect();
      if (timer) clearTimeout(timer);
      // A cleanup before the intro finished (unmount, key change) leaves the real state in place.
      if (!done) {
        setLit(null);
        // Release the token we took: a re-run after this cleanup (StrictMode, key change) must be able to arm again.
        if (armedFor.current === token) armedFor.current = null;
      }
    };
    // `target` is read through a ref on purpose: live data must not restart the intro.
  }, [enabled, hold, hasTarget, playKey, pace, threshold]);

  return { ref, lit };
}

/* ==========================================================================
 * Draw-in / count-up / change-flash — calm one-shot flourishes on top of values
 * that are already true. They reuse the play-once store above (`wasPlayed` /
 * `remember`), so a remount or a refetch never replays them in the same tab.
 *
 * The first render decides synchronously: anything that cannot or should not
 * animate (no IntersectionObserver, reduced motion, hidden tab, already played,
 * already scrolled past) starts in the FINAL state and never shows an
 * intermediate one.
 * ========================================================================== */

export type DrawPhase = 'final' | 'pre' | 'play';

function prefersReduced(): boolean {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function canAnimate(playKey: string | undefined, enabled: boolean): boolean {
  if (!enabled || typeof window === 'undefined' || typeof IntersectionObserver === 'undefined') return false;
  if (prefersReduced()) return false;
  if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return false;
  return !wasPlayed(playKey);
}

export interface PlayOnViewOptions {
  /** Same key => played once per tab session; omitted => once per mount. */
  playKey?: string;
  threshold?: number;
  enabled?: boolean;
  /** Stay in `pre` while true (e.g. wait for a stepper to finish). Never for ever: released after 8s. */
  hold?: boolean;
}

/**
 * `final` = show the real value, `pre` = the empty starting pose (applied only when JS decided to play),
 * `play` = transition to the real value. The phase never goes back, so later data changes never replay it.
 */
export function usePlayOnView<T extends Element = HTMLElement>({ playKey, threshold = 0.4, enabled = true, hold = false }: PlayOnViewOptions = {}) {
  const ref = React.useRef<T>(null);
  const [phase, setPhase] = React.useState<DrawPhase>(() => (canAnimate(playKey, enabled) ? 'pre' : 'final'));
  const seen = React.useRef(false);
  const [released, setReleased] = React.useState(!hold);
  const phaseRef = React.useRef(phase);
  phaseRef.current = phase;
  const releasedRef = React.useRef(released);
  releasedRef.current = released;

  React.useEffect(() => {
    if (!hold) setReleased(true);
    else {
      const giveUp = setTimeout(() => setReleased(true), 8000);
      return () => clearTimeout(giveUp);
    }
  }, [hold]);

  const go = React.useCallback(() => {
    if (phaseRef.current !== 'pre') return;
    remember(playKey);
    setPhase('play');
  }, [playKey]);

  React.useLayoutEffect(() => {
    if (phaseRef.current !== 'pre') return;
    const node = ref.current;
    if (!node) return setPhase('final');
    const box = node.getBoundingClientRect();
    // Already scrolled past, or unmeasurable: show the real state, spend nothing.
    if (box.bottom < 0 || !box.width || !box.height) return setPhase('final');
    const t = Math.max(0.05, Math.min(threshold, box.height ? (0.9 * window.innerHeight) / box.height : threshold));
    const io = new IntersectionObserver(
      entries => {
        if (!entries.some(e => e.isIntersecting && e.intersectionRatio >= t - 0.01)) return;
        io.disconnect();
        seen.current = true;
        if (releasedRef.current) go();
      },
      { threshold: t },
    );
    io.observe(node);
    /*
     * شبكة أمان: رسمٌ لم يُرَ يبقى فارغاً للأبد — في لقطة صفحة كاملة، في الطباعة، وفي
     * WebView لا يُطلق IntersectionObserver (كان «نبض الأسبوع» و«توزيع المخاطر» فارغين).
     * بعد مهلة قصيرة أو قبل الطباعة تُعرض الحالة النهائية بلا حركة.
     */
    const settle = () => { if (phaseRef.current === 'pre') { io.disconnect(); setPhase('final'); } };
    const timer = window.setTimeout(settle, 2500);
    window.addEventListener('beforeprint', settle);
    return () => { io.disconnect(); window.clearTimeout(timer); window.removeEventListener('beforeprint', settle); };
  }, [playKey, threshold, go]);

  // The element was seen while held: start as soon as the hold is released.
  React.useEffect(() => {
    if (released && seen.current) go();
  }, [released, go]);

  return { ref, phase, drawing: phase === 'pre' };
}

const easeOut = (t: number) => 1 - Math.pow(1 - t, 3);

/** 0 -> value once when first seen (<= 900ms). After it played, value changes snap. Final value whenever unsure. */
export function useCountUp<T extends Element = HTMLElement>(value: number, { playKey, duration = 700, threshold = 0.4, enabled = true }: { playKey?: string; duration?: number; threshold?: number; enabled?: boolean } = {}) {
  const { ref, phase } = usePlayOnView<T>({ playKey, threshold, enabled });
  const [t, setT] = React.useState(0);
  React.useEffect(() => {
    if (phase !== 'play') return;
    const ms = Math.min(900, duration);
    const start = performance.now();
    let raf = 0;
    const step = (now: number) => {
      const p = Math.max(0, Math.min(1, (now - start) / ms)); /* a first frame stamped before `start` must not yield a negative count */
      setT(p);
      if (p < 1) raf = requestAnimationFrame(step);
    };
    raf = requestAnimationFrame(step);
    return () => cancelAnimationFrame(raf);
  }, [phase]);
  const decimals = Number.isInteger(value) ? 0 : Math.min(2, (String(value).split('.')[1] ?? '').length);
  const factor = Math.pow(10, decimals);
  const shown = phase === 'final' || t >= 1 ? value : Math.round(value * easeOut(t) * factor) / factor;
  return { ref, shown };
}

/**
 * One soft highlight when `signal` changes AFTER the first render (never on mount, never looping).
 * Returns a data-flash value ('a' | 'b', alternating so the CSS animation restarts) or undefined.
 */
export function useChangeFlash(signal: unknown): 'a' | 'b' | undefined {
  const prev = React.useRef(signal);
  const [state, setState] = React.useState({ n: 0, on: false });
  React.useEffect(() => {
    if (Object.is(prev.current, signal)) return;
    prev.current = signal;
    setState(s => ({ n: s.n + 1, on: true }));
    const id = setTimeout(() => setState(s => ({ ...s, on: false })), 1400);
    return () => clearTimeout(id);
  }, [signal]);
  return state.on ? (state.n % 2 ? 'a' : 'b') : undefined;
}
