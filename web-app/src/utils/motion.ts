import { useLayoutEffect, useRef, useState } from 'react';
import { gsap } from 'gsap';

export function useEntrance<T extends HTMLElement>(key: unknown, disabled: boolean, x = 0, y = 10) {
  const ref = useRef<T>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el || disabled) return;
    const media = gsap.matchMedia();
    media.add('(prefers-reduced-motion: no-preference)', () => {
      gsap.fromTo(el, { opacity: 0.35, x, y }, {
        opacity: 1, x: 0, y: 0, duration: el.closest('.tier-balanced') ? 0.2 : 0.34,
        ease: 'power3.out', clearProps: 'transform,opacity',
      });
    });
    return () => media.revert();
  }, [key, disabled, x, y]);
  return ref;
}

// Retain the outgoing panel until its tween finishes. A rapid reopen cancels the
// unmount and animates from the current position instead of jumping to the edge.
export function usePanel(key: string, disabled: boolean, x: number, y: number) {
  const ref = useRef<HTMLDivElement>(null);
  const [previous, setPrevious] = useState('');
  const entered = useRef('');
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const query = window.matchMedia('(prefers-reduced-motion: reduce)');
    let tween: gsap.core.Tween | undefined;
    function finish() {
      tween?.kill();
      gsap.set(el, { clearProps: 'transform,opacity' });
      setPrevious(key);
      entered.current = key;
    }
    if (disabled || query.matches) {
      finish();
      return;
    }
    if (key) {
      setPrevious(key);
      if (entered.current !== key) gsap.set(el, { x, y, opacity: 0.4 });
      entered.current = key;
    }
    tween = gsap.to(el, {
      x: key ? 0 : x, y: key ? 0 : y, opacity: key ? 1 : 0,
      duration: key ? 0.32 : 0.16, ease: key ? 'power3.out' : 'power2.in',
      onComplete: finish,
    });
    query.addEventListener('change', finish);
    return () => {
      query.removeEventListener('change', finish);
      tween?.kill();
    };
  }, [key, disabled, x, y]);
  return { ref, visible: key || previous };
}
