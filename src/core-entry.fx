/**
 * htmFX Core Entry (.fx)
 * Lightweight ESM entrypoint for ambient backgrounds, canvas dividers, and <hx-viewport> blocks
 * without heavy 6-DOF rigid bodies or SpatialEdgeDB.
 */

export * from './core/math.fx';
export * from './core/camera.fx';
export * from './core/geometry.fx';
export * from './core/materials.fx';
export * from './core/engine.fx';

export * from './physics/fog-field.fx';
export * from './physics/attenuation.fx';

export * from './parser/units.fx';
export * from './parser/macro-parser.fx';
export * from './parser/mx-grammar.fx';

export * from './presets/environments.fx';
export * from './presets/atmospheres.fx';

export * from './htmx/htmx-bridge.fx';
export * from './htmxpro/htmxpro-directive.fx';

import { HxViewportElement } from './elements/hx-viewport.fx';
import { HxParticleElement } from './elements/hx-particle.fx';
import { HxEmitterElement } from './elements/hx-emitter.fx';
import { HxLightElement } from './elements/hx-light.fx';
import { HtmxBridge } from './htmx/htmx-bridge.fx';
import { HtmxProDirective, SPATIAL_MOUNT_SELECTORS } from './htmxpro/htmxpro-directive.fx';

export {
  HtmxProDirective,
  SPATIAL_MOUNT_SELECTORS,
  HxViewportElement,
  HxParticleElement,
  HxEmitterElement,
  HxLightElement
};

if (typeof window !== 'undefined' && typeof customElements !== 'undefined') {
  if (!customElements.get('hx-viewport')) customElements.define('hx-viewport', HxViewportElement);
  if (!customElements.get('hx-particle')) customElements.define('hx-particle', HxParticleElement);
  if (!customElements.get('hx-emitter')) customElements.define('hx-emitter', HxEmitterElement);
  if (!customElements.get('hx-light')) customElements.define('hx-light', HxLightElement);

  HtmxBridge.init();
  HtmxProDirective.register();

  const globalObj = window as any;
  globalObj.htmFX = globalObj.HtmFX = {
    version: '1.2.0-core',
    selectors: SPATIAL_MOUNT_SELECTORS,
    mount: HtmxProDirective.mount,
    mountAll: HtmxProDirective.mountAll,
    clearFallback: HtmxProDirective.clearFallback,
    pause: HtmxProDirective.pause,
    resume: HtmxProDirective.resume,
    dispose: HtmxProDirective.dispose,
    applyStreamPatch: HtmxBridge.applyStreamPatch,
    applyStreamPatches: HtmxBridge.applyStreamPatches,
    decodeHyHookFrame: HtmxBridge.decodeHyHookFrame,
    elements: {
      HxViewportElement,
      HxParticleElement,
      HxEmitterElement,
      HxLightElement
    }
  };
}
