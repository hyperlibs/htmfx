import { describe, it, expect } from 'bun:test';
import { readdirSync, readFileSync, statSync } from 'fs';
import { join, resolve } from 'path';
import { HtmxProDirective, SPATIAL_MOUNT_SELECTORS } from '../src/htmxpro/htmxpro-directive.fx';
import { HtmxBridge, StreamPatch } from '../src/htmx/htmx-bridge.fx';
import { ErrorReporter } from '../src/diagnostic/error-reporter.fx';

function collectFxFiles(dir: string): string[] {
  const files: string[] = [];
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) {
      files.push(...collectFxFiles(full));
    } else if (full.endsWith('.fx')) {
      files.push(full);
    }
  }
  return files;
}

describe('htmfx Sync 1.0 Checklist Verification', () => {
  it('locks the exact HxSpatial delegated selectors on SPATIAL_MOUNT_SELECTORS', () => {
    expect(SPATIAL_MOUNT_SELECTORS).toContain('[hx-3d]');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('[hx-spatial]');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('[\\33 denv]');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('[\\33 datmos]');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('[\\33 dfx]');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('hx-viewport');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('hx-mesh');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('hx-particle');
    expect(SPATIAL_MOUNT_SELECTORS).toContain('hx-light');
  });

  it('clears @diag FX-0404 fallback hooks cleanly via clearFallback()', () => {
    let clearedCode: string | null = null;
    (globalThis as any).window = {
      HxSpatial: {
        clearFallback: (code: string) => {
          clearedCode = code;
        }
      }
    };

    HtmxProDirective.clearFallback();
    expect(clearedCode).toBe('FX-0404');
    delete (globalThis as any).window;
  });

  it('decodes hy-hook binary frames and applies canonical StreamPatch updates', () => {
    const attrs: Record<string, string> = {};
    let synced = false;
    const mockTarget = {
      setAttribute: (k: string, v: string) => { attrs[k] = v; },
      syncSpatialState: () => { synced = true; }
    };
    const mockRoot = {
      querySelector: (sel: string) => (sel === '#hero-mesh' ? mockTarget : null)
    } as any;

    const patch: StreamPatch = {
      txId: 'tx-991',
      sub: 'scene-1',
      dom: 'spatial',
      target: '#hero-mesh',
      op: 'set',
      prop: 'position',
      val: [10, 20, -5],
      inverse: [0, 0, 0],
      ts: 1735541774000
    };

    const encoded = new TextEncoder().encode(JSON.stringify(patch));
    const decoded = HtmxBridge.decodeHyHookFrame(encoded);
    expect(decoded.length).toBe(1);
    expect(decoded[0].txId).toBe('tx-991');

    const applied = HtmxBridge.applyStreamPatches(decoded, mockRoot);
    expect(applied).toBe(1);
    expect(attrs['xyz']).toBe('10, 20, -5');
    expect(synced).toBe(true);
  });

  it('emits SARIF 2.1.0 diagnostics with confidence and safe_replacement', () => {
    const diag = {
      code: 'FX-0404',
      type: 'DIRECTIVE_ERROR' as const,
      severity: 'warning' as const,
      description: 'Spatial companion fallback active',
      culprit: '<hx-viewport 3denv="$outdoor">',
      fix_suggestion: 'Load dist/htmfx-core.esm.js',
      safe_replacement: '<script type="module" src="/dist/htmfx-core.esm.js"></script>',
      confidence: 0.98,
      timestamp: '2026-12-30T07:00:00Z'
    };

    const sarif = ErrorReporter.toSarif(diag);
    expect(sarif.version).toBe('2.1.0');
    expect(sarif.runs[0].tool.driver.name).toBe('htmfx');
    expect(sarif.runs[0].results[0].ruleId).toBe('FX-0404');
    expect(sarif.runs[0].results[0].level).toBe('warning');
    expect(sarif.runs[0].results[0].properties.confidence).toBe(0.98);
    expect(sarif.runs[0].results[0].properties.safe_replacement).toContain('htmfx-core.esm.js');
  });

  it('enforces strict CSP Level 3 and zero duplicate SSE/WebSocket clients across src/', () => {
    const srcFiles = collectFxFiles(resolve(__dirname, '../src'));
    expect(srcFiles.length).toBeGreaterThan(20);

    for (const file of srcFiles) {
      const content = readFileSync(file, 'utf-8');
      expect(content).not.toMatch(/\beval\s*\(/);
      expect(content).not.toMatch(/\bnew\s+Function\s*\(/);
      expect(content).not.toMatch(/\bnew\s+EventSource\s*\(/);
      expect(content).not.toMatch(/\bnew\s+WebSocket\s*\(/);
    }
  });
});
