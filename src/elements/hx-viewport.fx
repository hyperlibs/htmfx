/**
 * htmFX <hx-viewport> Web Component (.fx)
 * Supports poster fallback, prefers-reduced-motion, lazy load (visible|click|idle),
 * pause()/resume()/dispose() editor lifecycle, and idempotent mounting.
 */

import { Engine } from '../core/engine.fx';
import { MacroParser } from '../parser/macro-parser.fx';
import { ENV_PRESETS } from '../presets/environments.fx';
import { ATMOS_PRESETS } from '../presets/atmospheres.fx';
import { CameraMode } from '../core/camera.fx';
import { Vector3 } from '../core/math.fx';
import { HtmxBridge } from '../htmx/htmx-bridge.fx';

export type ViewportLoadMode = 'visible' | 'click' | 'idle';

export class HxViewportElement extends HTMLElement {
  engine: Engine | null = null;
  private canvas: HTMLCanvasElement | null = null;
  private posterImg: HTMLImageElement | null = null;
  private resizeObserver: ResizeObserver | null = null;
  private intersectionObserver: IntersectionObserver | null = null;
  private isPausedState: boolean = false;
  private isMountedState: boolean = false;
  private clickHandler: (() => void) | null = null;

  static get observedAttributes(): string[] {
    return [
      'src',
      'poster',
      'env',
      '3denv',
      'atmos',
      '3datmos',
      'camera',
      '3dcamera',
      'fx',
      '3dfx',
      'height',
      'interactive',
      'load',
      'width'
    ];
  }

  private prefersReducedMotion(): boolean {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return false;
    try {
      return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    } catch {
      return false;
    }
  }

  private isInteractive(): boolean {
    if (!this.hasAttribute('interactive')) return false;
    const val = this.getAttribute('interactive');
    return val !== 'false' && val !== '0';
  }

  private getLoadMode(): ViewportLoadMode {
    const mode = (this.getAttribute('load') || 'visible').toLowerCase();
    if (mode === 'click' || mode === 'idle') return mode;
    return 'visible';
  }

  connectedCallback(): void {
    this.ensureShadowDOM();
    this.syncPosterAndStyles();

    if (this.prefersReducedMotion()) {
      this.showPoster(true);
      HtmxBridge.init();
      return;
    }

    if (this.engine && !this.engine.isDisposed) {
      // Idempotent re-attach: never spawn a second WebGL context
      if (!this.isPausedState) {
        this.engine.resume();
      }
      HtmxBridge.init();
      return;
    }

    this.scheduleMount();
    HtmxBridge.init();
  }

  disconnectedCallback(): void {
    this.dispose();
  }

  attributeChangedCallback(name: string, oldValue: string, newValue: string): void {
    if (oldValue === newValue) return;
    if (name === 'poster' || name === 'height' || name === 'width') {
      this.syncPosterAndStyles();
      return;
    }
    if (name === 'interactive' && this.engine) {
      this.engine.interactive = this.isInteractive();
      return;
    }
    if (this.engine && !this.engine.isDisposed) {
      this.applyDirectives();
    }
  }

  private ensureShadowDOM(): void {
    if (this.shadowRoot) return;
    const shadow = this.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = `
      :host {
        display: block;
        position: relative;
        width: 100%;
        height: 100%;
        min-height: 300px;
        overflow: hidden;
        background: #000;
      }
      canvas {
        display: block;
        width: 100%;
        height: 100%;
        touch-action: none;
      }
      img.poster-layer {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        object-fit: cover;
        z-index: 1;
        transition: opacity 0.2s ease;
      }
      img.poster-layer.hidden {
        opacity: 0;
        pointer-events: none;
      }
      .hud-layer {
        position: absolute;
        inset: 0;
        z-index: 2;
        pointer-events: none;
      }
      ::slotted(*) {
        pointer-events: auto;
      }
    `;
    shadow.appendChild(style);

    this.canvas = document.createElement('canvas');
    shadow.appendChild(this.canvas);

    this.posterImg = document.createElement('img');
    this.posterImg.className = 'poster-layer';
    this.posterImg.alt = '3D Scene Poster';
    shadow.appendChild(this.posterImg);

    const slot = document.createElement('slot');
    const hud = document.createElement('div');
    hud.className = 'hud-layer';
    hud.appendChild(slot);
    shadow.appendChild(hud);
  }

  private syncPosterAndStyles(): void {
    const posterUrl = this.getAttribute('poster');
    if (this.posterImg) {
      if (posterUrl) {
        this.posterImg.src = posterUrl;
        this.showPoster(!this.engine || this.isPausedState || this.prefersReducedMotion());
      } else {
        this.showPoster(false);
      }
    }

    const height = this.getAttribute('height');
    if (height && this.style) {
      this.style.height = height;
    }
    const width = this.getAttribute('width');
    if (width && this.style) {
      this.style.width = width;
    }
  }

  private showPoster(visible: boolean): void {
    if (!this.posterImg) return;
    const hasPoster = Boolean(this.getAttribute('poster'));
    if (visible && hasPoster) {
      this.posterImg.classList.remove('hidden');
      this.posterImg.style.display = 'block';
    } else {
      this.posterImg.classList.add('hidden');
      this.posterImg.style.display = 'none';
    }
  }

  private scheduleMount(): void {
    if (this.isMountedState) return;
    const loadMode = this.getLoadMode();

    if (loadMode === 'click') {
      this.showPoster(true);
      this.clickHandler = () => {
        if (this.clickHandler) {
          this.removeEventListener('click', this.clickHandler);
          this.clickHandler = null;
        }
        this.mountEngine();
      };
      this.addEventListener('click', this.clickHandler);
      return;
    }

    if (loadMode === 'idle') {
      this.showPoster(true);
      const ric = (typeof window !== 'undefined' && (window as any).requestIdleCallback)
        ? (window as any).requestIdleCallback
        : (cb: () => void) => setTimeout(cb, 1);
      ric(() => this.mountEngine());
      return;
    }

    // Default: 'visible'
    if (typeof IntersectionObserver !== 'undefined') {
      this.showPoster(true);
      this.intersectionObserver = new IntersectionObserver((entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            this.intersectionObserver?.disconnect();
            this.intersectionObserver = null;
            this.mountEngine();
            break;
          }
        }
      });
      this.intersectionObserver.observe(this);
    } else {
      this.mountEngine();
    }
  }

  mountEngine(): void {
    if (this.isMountedState && this.engine && !this.engine.isDisposed) return;
    if (!this.canvas || this.prefersReducedMotion()) return;

    this.isMountedState = true;
    try {
      this.engine = new Engine(this.canvas);
      this.engine.interactive = this.isInteractive();
      this.applyDirectives();

      if (this.isPausedState) {
        this.engine.pause();
        this.showPoster(true);
      } else {
        this.engine.start();
        this.showPoster(false);
      }

      if (typeof ResizeObserver !== 'undefined' && !this.resizeObserver) {
        this.resizeObserver = new ResizeObserver(() => {
          this.engine?.resize();
        });
        this.resizeObserver.observe(this);
      }
    } catch (e) {
      this.isMountedState = false;
      this.showPoster(true);
      console.error('[htmFX] Failed to initialize WebGL viewport:', e);
    }
  }

  pause(): void {
    this.isPausedState = true;
    this.engine?.pause();
    this.showPoster(true);
  }

  resume(): void {
    if (this.prefersReducedMotion()) return;
    this.isPausedState = false;
    if (!this.engine || this.engine.isDisposed) {
      this.mountEngine();
    } else {
      this.engine.resume();
    }
    this.showPoster(false);
  }

  dispose(): void {
    if (this.clickHandler) {
      this.removeEventListener('click', this.clickHandler);
      this.clickHandler = null;
    }
    if (this.intersectionObserver) {
      this.intersectionObserver.disconnect();
      this.intersectionObserver = null;
    }
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    if (this.engine) {
      this.engine.dispose();
      this.engine = null;
    }
    this.isMountedState = false;
    this.showPoster(true);
  }

  applyDirectives(): void {
    if (!this.engine) return;

    this.engine.interactive = this.isInteractive();

    const envAttr = this.getAttribute('env') || this.getAttribute('3denv') || '$outdoor';
    const envMacro = MacroParser.parseSingle(envAttr);
    const preset = ENV_PRESETS[envMacro.name] || ENV_PRESETS['outdoor'];

    this.engine.clearColor = [...preset.clearColor];
    this.engine.sunDirection = preset.sunDirection.clone();
    this.engine.sunColor = [...preset.sunColor];
    this.engine.ambientLight = [...preset.ambientLight];

    this.engine.fogField.config.baseDensity = preset.fogDensity;
    this.engine.fogField.config.scaleHeight = preset.fogScaleHeight;
    this.engine.fogField.config.color = [...preset.fogColor];
    this.engine.fogField.config.referenceAltitude = preset.altitudeM;

    const atmosAttr = this.getAttribute('atmos') || this.getAttribute('3datmos');
    if (atmosAttr) {
      const parsedAtmos = MacroParser.parseDirectives(atmosAttr);
      for (const m of parsedAtmos.macros) {
        const atmosPreset = ATMOS_PRESETS[m.name];
        if (atmosPreset) {
          if (m.args.density !== undefined) {
            this.engine.fogField.config.baseDensity = Number(m.args.density);
          } else {
            this.engine.fogField.config.baseDensity = atmosPreset.fogDensity;
          }

          if (atmosPreset.particleType && !this.querySelector('hx-particle')) {
            this.engine.addParticleEmitter(
              atmosPreset.particleType,
              atmosPreset.particleCount ?? 1000,
              atmosPreset.particleColor ?? [1, 1, 1, 0.5],
              new Vector3(0, 5, 0)
            );
          }
        }
      }
    }

    const camAttr = this.getAttribute('camera') || this.getAttribute('3dcamera');
    if (camAttr) {
      const camMacro = MacroParser.parseSingle(camAttr);
      const mode = (camMacro.name || preset.defaultCamera) as CameraMode;
      this.engine.camera.setMode(mode);
    } else {
      this.engine.camera.setMode(preset.defaultCamera);
    }
  }

  refreshScene(): void {
    this.applyDirectives();
  }
}
