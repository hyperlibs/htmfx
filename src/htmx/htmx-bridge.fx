/**
 * htmFX Hypermedia & HTMX Event Bridge (.fx)
 */

export class HtmxBridge {
  private static observer: MutationObserver | null = null;
  private static isInitialized = false;

  static init(): void {
    if (this.isInitialized) return;
    this.isInitialized = true;

    if (typeof MutationObserver !== 'undefined') {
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
        attributeFilter: ['xyz', 'rotation', 'scale', '3denv', '3datmos', '3dcamera', 'material', 'color']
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

    const win = window as any;
    if (win.htmx && typeof win.htmx.defineExtension === 'function') {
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
  }

  static emitSpatialEvent(element: HTMLElement, eventName: string, detail: any = {}): void {
    const customEvent = new CustomEvent(eventName, {
      bubbles: true,
      cancelable: true,
      detail
    });

    element.dispatchEvent(customEvent);

    const win = window as any;
    if (win.htmx && typeof win.htmx.trigger === 'function') {
      win.htmx.trigger(element, eventName, detail);
    }
  }
}
