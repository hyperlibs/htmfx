/**
 * htmFX Hypermedia, hy-hook StreamPatch & HTMX Event Bridge (.fx)
 * Delegates transport to hy-hook.js (zero duplicate SSE/WebSocket clients).
 */

export interface StreamPatch {
  txId?: string;
  sub?: string;
  dom?: string;
  target: string;
  op: 'set' | 'update' | 'attr' | 'remove' | 'trigger' | 'pause' | 'resume' | 'dispose';
  prop?: string;
  val?: any;
  inverse?: any;
  ts?: number;
}

export class HtmxBridge {
  private static observer: MutationObserver | null = null;
  private static isInitialized = false;

  static init(): void {
    if (this.isInitialized) return;
    this.isInitialized = true;

    if (typeof MutationObserver !== 'undefined' && typeof document !== 'undefined' && document.body) {
      this.observer = new MutationObserver((mutations) => {
        for (const mutation of mutations) {
          if (mutation.type === 'childList') {
            mutation.addedNodes.forEach(node => {
              if (node instanceof HTMLElement && node.tagName.toLowerCase().startsWith('hx-')) {
                const customEl = node as any;
                if (typeof customEl.syncSpatialState === 'function') {
                  customEl.syncSpatialState();
                }
              }
            });
          }
        }
      });

      this.observer.observe(document.body, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['xyz', 'rotation', 'scale', '3denv', '3datmos', '3dcamera', '3dfx', 'env', 'atmos', 'camera', 'fx', 'material', 'color']
      });
    }

    const disposeInSubtree = (root: any) => {
      if (!root) return;
      if (typeof root.dispose === 'function') {
        root.dispose();
      } else if (root.__htmfx_engine && typeof root.__htmfx_engine.dispose === 'function') {
        root.__htmfx_engine.dispose();
        delete root.__htmfx_engine;
      }
      const viewports = root.querySelectorAll?.('hx-viewport, canvas') || [];
      viewports.forEach((vp: any) => {
        if (typeof vp.dispose === 'function') {
          vp.dispose();
        } else if (vp.__htmfx_engine && typeof vp.__htmfx_engine.dispose === 'function') {
          vp.__htmfx_engine.dispose();
          delete vp.__htmfx_engine;
        }
      });
    };

    const win = typeof window !== 'undefined' ? (window as any) : null;
    if (win?.htmx && typeof win.htmx.defineExtension === 'function') {
      win.htmx.defineExtension('htmfx', {
        onEvent: (name: string, evt: any) => {
          if (name === 'htmx:beforeCleanupElement' || name === 'htmx:beforeSwap') {
            disposeInSubtree(evt.detail?.elt || evt.detail?.target);
          } else if (name === 'htmx:afterSwap' || name === 'htmx:afterSettle') {
            const target = evt.detail?.target;
            if (target) {
              const viewports = target.querySelectorAll?.('hx-viewport') || [];
              viewports.forEach((vp: any) => {
                if (typeof vp.refreshScene === 'function') {
                  vp.refreshScene();
                }
              });
            }
          }
          return true;
        }
      });
    }

    if (typeof document !== 'undefined') {
      document.addEventListener('htmx:beforeCleanupElement', (e: any) => {
        disposeInSubtree(e.detail?.elt || e.target);
      });

      document.addEventListener('htmx:beforeSwap', (e: any) => {
        disposeInSubtree(e.detail?.target);
      });

      document.addEventListener('htmx:afterSwap', (e: any) => {
        const target = e.detail?.target;
        if (target) {
          const viewports = target.querySelectorAll?.('hx-viewport') || [];
          viewports.forEach((vp: any) => {
            if (typeof vp.refreshScene === 'function') {
              vp.refreshScene();
            }
          });
        }
      });

      // Subscribe to hyperstackhtmx hy-hook StreamPatch & binary frame events
      const handlePatchEvent = (e: any) => {
        const payload = e.detail;
        if (!payload) return;
        if (payload instanceof ArrayBuffer || ArrayBuffer.isView(payload)) {
          const patches = HtmxBridge.decodeHyHookFrame(payload);
          HtmxBridge.applyStreamPatches(patches);
        } else if (Array.isArray(payload)) {
          HtmxBridge.applyStreamPatches(payload);
        } else if (typeof payload === 'object') {
          HtmxBridge.applyStreamPatch(payload as StreamPatch);
        }
      };

      document.addEventListener('hy-hook:patch', handlePatchEvent);
      document.addEventListener('hy-hook:frame', handlePatchEvent);
      document.addEventListener('htmfx:patch', handlePatchEvent);
      document.addEventListener('htmx:streamPatch', handlePatchEvent);
    }
  }

  /**
   * Decodes a hy-hook binary frame (Uint8Array / ArrayBuffer) into StreamPatch[].
   */
  static decodeHyHookFrame(frame: ArrayBuffer | ArrayBufferView): StreamPatch[] {
    const bytes = frame instanceof ArrayBuffer
      ? new Uint8Array(frame)
      : new Uint8Array(frame.buffer, frame.byteOffset, frame.byteLength);
    const text = new TextDecoder().decode(bytes).trim();
    if (!text) return [];

    // Support JSON StreamPatch or array of StreamPatches
    if (text.startsWith('{') || text.startsWith('[')) {
      const parsed = JSON.parse(text);
      return Array.isArray(parsed) ? parsed : [parsed];
    }

    return [];
  }

  static applyStreamPatches(patches: StreamPatch[], root?: Document | HTMLElement): number {
    let applied = 0;
    for (const patch of patches) {
      if (HtmxBridge.applyStreamPatch(patch, root)) {
        applied++;
      }
    }
    return applied;
  }

  /**
   * Applies a canonical hyperstackhtmx StreamPatch ({ txId, sub, dom, target, op, prop, val, inverse, ts })
   * onto a spatial target element without duplicating state stores.
   */
  static applyStreamPatch(patch: StreamPatch, root?: Document | HTMLElement): boolean {
    if (!patch || !patch.target) return false;
    const scope = root || (typeof document !== 'undefined' ? document : null);
    if (!scope || typeof (scope as any).querySelector !== 'function') return false;

    let el: any = null;
    try {
      el = (scope as any).querySelector(patch.target);
    } catch {
      if (typeof (scope as any).getElementById === 'function') {
        el = (scope as any).getElementById(patch.target.replace(/^#/, ''));
      }
    }
    if (!el) return false;

    if (patch.op === 'pause') {
      el.pause?.();
      return true;
    }
    if (patch.op === 'resume') {
      el.resume?.();
      return true;
    }
    if (patch.op === 'dispose') {
      el.dispose?.();
      return true;
    }
    if (patch.op === 'remove') {
      el.dispose?.();
      el.remove?.();
      return true;
    }
    if (patch.op === 'trigger') {
      HtmxBridge.emitSpatialEvent(el, patch.prop || 'htmfx:trigger', {
        txId: patch.txId,
        val: patch.val,
        ts: patch.ts
      });
      return true;
    }

    // 'set' | 'update' | 'attr'
    if (patch.prop) {
      const attrName = patch.prop === 'position' ? 'xyz' : patch.prop;
      const valStr = Array.isArray(patch.val)
        ? patch.val.join(', ')
        : typeof patch.val === 'object' && patch.val !== null && 'x' in patch.val
          ? `${patch.val.x}, ${patch.val.y}, ${patch.val.z}`
          : String(patch.val ?? '');

      if (typeof el.setAttribute === 'function') {
        el.setAttribute(attrName, valStr);
      }
      if (typeof el.syncSpatialState === 'function') {
        el.syncSpatialState();
      } else if (typeof el.refreshScene === 'function') {
        el.refreshScene();
      }
      return true;
    }

    return false;
  }

  static emitSpatialEvent(element: HTMLElement, eventName: string, detail: any = {}): void {
    const customEvent = new CustomEvent(eventName, {
      bubbles: true,
      cancelable: true,
      detail
    });

    element.dispatchEvent(customEvent);

    const win = typeof window !== 'undefined' ? (window as any) : null;
    if (win?.htmx && typeof win.htmx.trigger === 'function') {
      win.htmx.trigger(element, eventName, detail);
    }
  }
}
