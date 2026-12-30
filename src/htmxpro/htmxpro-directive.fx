/**
 * htmFX HTMX PRO / Hyperstack Directives & Signals Companion Bridge (.fx)
 * Locks window.htmFX spatial mount contract for HxSpatial selectors,
 * clears @diag FX-0404 fallback, and syncs with HxBolt.ticker.
 */

import { Engine } from '../core/engine.fx';
import { MacroParser } from '../parser/macro-parser.fx';
import { UnitParser } from '../parser/units.fx';

export const SPATIAL_MOUNT_SELECTORS = [
  '[hx-3d]',
  '[hx-spatial]',
  '[\\33 denv]',
  '[\\33 datmos]',
  '[\\33 dfx]',
  'hx-viewport',
  'hx-mesh',
  'hx-particle',
  'hx-light'
] as const;

export class HtmxProDirective {
  private static registered = false;
  private static activeEngines = new Set<Engine>();

  static registerEngine(engine: Engine): void {
    this.activeEngines.add(engine);
  }

  static unregisterEngine(engine: Engine): void {
    this.activeEngines.delete(engine);
  }

  static hasHxBoltTicker(): boolean {
    if (typeof window === 'undefined') return false;
    const win = window as any;
    return Boolean(win.HxBolt && win.HxBolt.ticker && typeof win.HxBolt.ticker.subscribe === 'function');
  }

  /**
   * Clears any @diag FX-0404 fallback notices/attributes rendered by HxSpatial before htmFX loaded.
   */
  static clearFallback(): void {
    if (typeof document !== 'undefined') {
      try {
        const fallbacks = document.querySelectorAll('[data-hx-diag="FX-0404"], [data-diag="FX-0404"], .hx-diag-fx-0404');
        fallbacks.forEach((el: any) => {
          if (el.classList?.contains?.('hx-diag-fx-0404')) {
            el.remove?.();
          } else {
            el.removeAttribute?.('data-hx-diag');
            el.removeAttribute?.('data-diag');
          }
        });
      } catch {
        // Ignore selector errors in minimal DOM mocks
      }

      try {
        document.dispatchEvent(new CustomEvent('htmfx:ready', {
          bubbles: true,
          detail: { clearedDiag: 'FX-0404', selectors: SPATIAL_MOUNT_SELECTORS }
        }));
      } catch {
        // Ignore in non-DOM test environments
      }
    }

    if (typeof window !== 'undefined') {
      const win = window as any;
      if (win.HxSpatial && typeof win.HxSpatial.clearFallback === 'function') {
        win.HxSpatial.clearFallback('FX-0404');
      }
      if (win.HxSpatial && typeof win.HxSpatial.onHtmfxLoaded === 'function') {
        win.HxSpatial.onHtmfxLoaded(win.htmFX);
      }
    }
  }

  static register(): void {
    if (this.registered) return;
    this.registered = true;

    const win = typeof window !== 'undefined' ? (window as any) : null;
    if (!win) return;

    // Direct registration with Hyperstack / HTMX PRO / HxSpatial directive pipeline
    const htmxEngine = win.Hyperstack || win.HTMXPRO || win.HxSpatial;
    if (htmxEngine && typeof htmxEngine.directive === 'function') {
      htmxEngine.directive('3d', (el: HTMLElement, binding: any) => {
        HtmxProDirective.mount(el, binding);
      });
      htmxEngine.directive('spatial', (el: HTMLElement, binding: any) => {
        HtmxProDirective.mount(el, binding);
      });
    }

    // Override requestAnimationFrame with HxBolt.ticker when htmx-bolt.js is present
    if (HtmxProDirective.hasHxBoltTicker()) {
      win.HxBolt.ticker.subscribe((timestamp: number, dt: number) => {
        const ticked = new Set<Engine>();

        HtmxProDirective.activeEngines.forEach(engine => {
          if (engine.isRunning && !engine.isDisposed) {
            engine.tick(dt, timestamp);
            ticked.add(engine);
          }
        });

        try {
          const viewports = document.querySelectorAll('hx-viewport');
          viewports.forEach((vp: any) => {
            if (vp.engine && vp.engine.isRunning && !vp.engine.isDisposed && !ticked.has(vp.engine)) {
              vp.engine.tick(dt, timestamp);
              ticked.add(vp.engine);
            }
          });
        } catch {
          // Safe fallback if querySelectorAll fails
        }
      });
    }

    HtmxProDirective.clearFallback();
    if (typeof document !== 'undefined') {
      HtmxProDirective.mountAll(document);
    }
  }

  /**
   * Queries and mounts all HxSpatial-delegated selectors safely and idempotently.
   */
  static mountAll(root: Document | HTMLElement = document): number {
    if (!root || typeof (root as any).querySelectorAll !== 'function') return 0;
    let mountedCount = 0;
    const seen = new Set<Element>();

    for (const selector of SPATIAL_MOUNT_SELECTORS) {
      try {
        const nodes = root.querySelectorAll(selector);
        nodes.forEach((node) => {
          if (seen.has(node)) return;
          seen.add(node);
          const el = node as HTMLElement;
          if (typeof (el as any).syncSpatialState === 'function') {
            (el as any).syncSpatialState();
            mountedCount++;
          } else if (typeof (el as any).mountEngine === 'function') {
            (el as any).mountEngine();
            mountedCount++;
          } else {
            HtmxProDirective.mount(el);
            mountedCount++;
          }
        });
      } catch {
        // Ignore invalid selector in older DOM polyfills
      }
    }
    return mountedCount;
  }

  /**
   * Mounts 3D spatial directives or initializes standalone canvas / host elements.
   * Supports [hx-3d], [hx-spatial], [\33 denv], [\33 datmos], [\33 dfx], and <hx-*> elements.
   */
  static mount(el: HTMLElement, binding?: any): Engine | null {
    if (!el) return null;
    const getAttr = (name: string) => (typeof el.getAttribute === 'function' ? el.getAttribute(name) : null);
    const value = typeof binding === 'string'
      ? binding
      : (binding?.value || binding?.expression || getAttr('hx-3d') || getAttr('hx-spatial') || '');

    const tagName = el.tagName?.toLowerCase() || '';
    if (tagName === 'hx-viewport') {
      if (typeof (el as any).mountEngine === 'function') {
        (el as any).mountEngine();
      }
      return (el as any).engine || null;
    }

    const isCanvas = tagName === 'canvas';
    const hasSpatialAttr = Boolean(
      getAttr('hx-3d') || getAttr('hx-spatial') || getAttr('3denv') || getAttr('3datmos') || getAttr('3dfx')
    );
    const isSpatialHost = Boolean(el.classList?.contains?.('spatial-host') || hasSpatialAttr);

    if (isCanvas) {
      const canvasEl = el as HTMLCanvasElement;
      let engine = (canvasEl as any).__htmfx_engine as Engine | undefined;

      if (!engine || engine.isDisposed) {
        engine = new Engine(canvasEl);
        (canvasEl as any).__htmfx_engine = engine;
        HtmxProDirective.registerEngine(engine);
        engine.start();
      }

      if (value) {
        HtmxProDirective.applyMacroAttributes(el, value);
      }
      return engine;
    }

    if (isSpatialHost) {
      if (value) {
        HtmxProDirective.applyMacroAttributes(el, value);
      }
    } else if (value) {
      const coords = UnitParser.parseVec3(value);
      el.setAttribute('xyz', `${coords[0]}, ${coords[1]}, ${coords[2]}`);
    }

    return null;
  }

  private static applyMacroAttributes(el: HTMLElement, value: string): void {
    const parsed = MacroParser.parseDirectives(value);
    for (const m of parsed.macros) {
      if (m.name.startsWith('env_') || m.name === 'space' || m.name === 'outdoor' || m.name === 'cyberpunk') {
        el.setAttribute('3denv', `$${m.name}`);
      } else if (m.name === 'orbit' || m.name === 'first_person' || m.name === 'cinematic') {
        el.setAttribute('3dcamera', `$${m.name}`);
      } else {
        el.setAttribute('3datmos', `$${m.name}`);
      }
    }
  }

  static pause(el: HTMLElement): void {
    const vp = el as any;
    if (typeof vp.pause === 'function') vp.pause();
    else if (vp.__htmfx_engine?.pause) vp.__htmfx_engine.pause();
  }

  static resume(el: HTMLElement): void {
    const vp = el as any;
    if (typeof vp.resume === 'function') vp.resume();
    else if (vp.__htmfx_engine?.resume) vp.__htmfx_engine.resume();
  }

  static dispose(el: HTMLElement): void {
    const vp = el as any;
    if (typeof vp.dispose === 'function') {
      vp.dispose();
    } else if (vp.__htmfx_engine) {
      HtmxProDirective.unregisterEngine(vp.__htmfx_engine);
      vp.__htmfx_engine.dispose?.();
      delete vp.__htmfx_engine;
    }
  }
}
