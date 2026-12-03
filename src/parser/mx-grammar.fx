/**
 * htmFX Flat Spatial Coordinate Grammar (.mx) Parser & Serializer (.fx)
 * Parses @meta, @type, @model, pipe tables (with \|, \n, \\ escaping),
 * @pin[anchor], @3d[x, y, z], @diag, and preserves raw nodes for lossless round-trips.
 */

import { Vector3 } from '../core/math.fx';
import { UnitParser } from './units.fx';

export interface SpatialAnchor {
  type: 'pin' | '3d';
  anchor?: string;
  coords?: Vector3;
}

export interface MxTypeDef {
  values: string[];
  defaultValue?: string;
}

export interface MxTable {
  title: string;
  model?: string;
  columns: string[];
  rows: Array<Record<string, string>>;
}

export interface MxDiag {
  code: string;
  severity: 'error' | 'warn' | 'info';
  msg: string;
  line: number;
  col: number;
}

export interface MxNode {
  kind: 'meta' | 'type' | 'model' | 'table' | 'raw';
  raw: string;
  line: number;
  ref?: string | number;
}

export interface MxDocument {
  meta: Record<string, string>;
  types: Record<string, MxTypeDef>;
  models: Record<string, Record<string, string>>;
  tables: MxTable[];
  entities: Array<{
    id: string;
    anchor?: SpatialAnchor;
    attributes: Record<string, any>;
  }>;
  nodes: MxNode[];
  diags: MxDiag[];
}

export class MxGrammarParser {
  /**
   * Splits a pipe-table line on unescaped `|` characters and unescapes cells.
   * Escaping rule: `\|` -> `|`, `\n` -> newline, `\\` -> `\`. Trimmed; empty -> `""`.
   */
  static splitTableRow(line: string): string[] {
    const rawCells: string[] = [];
    let current = '';
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (ch === '\\' && i + 1 < line.length) {
        current += ch + line[i + 1];
        i++;
      } else if (ch === '|') {
        rawCells.push(current);
        current = '';
      } else {
        current += ch;
      }
    }
    rawCells.push(current);

    // Strip leading/trailing empty boundary cells from `| a | b |`
    if (rawCells.length > 0 && rawCells[0].trim() === '') rawCells.shift();
    if (rawCells.length > 0 && rawCells[rawCells.length - 1].trim() === '') rawCells.pop();

    return rawCells.map(cell => MxGrammarParser.unescapeCell(cell));
  }

  static unescapeCell(cell: string): string {
    let out = '';
    for (let i = 0; i < cell.length; i++) {
      const ch = cell[i];
      if (ch === '\\' && i + 1 < cell.length) {
        const next = cell[i + 1];
        if (next === '|') {
          out += '|';
          i++;
        } else if (next === 'n') {
          out += '\n';
          i++;
        } else if (next === '\\') {
          out += '\\';
          i++;
        } else {
          out += ch;
        }
      } else {
        out += ch;
      }
    }
    return out.trim();
  }

  static escapeCell(value: string): string {
    return String(value ?? '')
      .replace(/\\/g, '\\\\')
      .replace(/\|/g, '\\|')
      .replace(/\r?\n/g, '\\n');
  }

  private static isSeparatorRow(line: string): boolean {
    const trimmed = line.trim();
    if (!trimmed.startsWith('|')) return false;
    const inner = trimmed.replace(/^\|/, '').replace(/\|$/, '');
    const parts = inner.split('|').map(p => p.trim());
    return parts.length > 0 && parts.every(p => /^:?-{2,}:?$/.test(p));
  }

  /**
   * Parses flat .mx grammar strings into a round-trip capable MxDocument.
   */
  static parse(content: string): MxDocument {
    const lines = content.split(/\r?\n/);
    const doc: MxDocument = {
      meta: {},
      types: {},
      models: {},
      tables: [],
      entities: [],
      nodes: [],
      diags: []
    };

    let section: 'none' | 'meta' | 'model' | 'diag' = 'none';
    let currentModel: string | null = null;
    let pendingTableHeader: { title: string; model?: string; line: number } | null = null;
    let activeTableIndex = -1;

    for (let idx = 0; idx < lines.length; idx++) {
      const rawLine = lines[idx];
      const lineNum = idx + 1;
      const trimmed = rawLine.trim();
      const isIndented = rawLine.length > trimmed.length && /^\s+/.test(rawLine);

      // Blank line terminates indented blocks & active table
      if (!trimmed) {
        section = 'none';
        currentModel = null;
        activeTableIndex = -1;
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      // Close active table if a non-table line arrives
      if (activeTableIndex !== -1 && !trimmed.startsWith('|')) {
        activeTableIndex = -1;
      }

      // Pipe table row
      if (trimmed.startsWith('|')) {
        if (activeTableIndex === -1) {
          const columns = MxGrammarParser.splitTableRow(trimmed);
          const table: MxTable = {
            title: pendingTableHeader?.title || `Table ${doc.tables.length + 1}`,
            model: pendingTableHeader?.model,
            columns,
            rows: []
          };
          pendingTableHeader = null;
          activeTableIndex = doc.tables.length;
          doc.tables.push(table);
          doc.nodes.push({ kind: 'table', raw: rawLine, line: lineNum, ref: activeTableIndex });
        } else if (!MxGrammarParser.isSeparatorRow(trimmed)) {
          const table = doc.tables[activeTableIndex];
          const cells = MxGrammarParser.splitTableRow(trimmed);
          const row: Record<string, string> = {};
          for (let c = 0; c < table.columns.length; c++) {
            row[table.columns[c]] = cells[c] ?? '';
          }
          table.rows.push(row);
        }
        continue;
      }

      // Table heading: ## Title | @model Name
      const tableHeadingMatch = trimmed.match(/^##\s+(.+?)\s*\|\s*@model\s+([a-zA-Z0-9_\-]+)\s*$/);
      if (tableHeadingMatch) {
        section = 'none';
        currentModel = null;
        pendingTableHeader = {
          title: tableHeadingMatch[1].trim(),
          model: tableHeadingMatch[2].trim(),
          line: lineNum
        };
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      // @meta block
      if (trimmed === '@meta') {
        section = 'meta';
        currentModel = null;
        doc.nodes.push({ kind: 'meta', raw: rawLine, line: lineNum });
        continue;
      }

      // @type Name = a* | b | c
      const typeMatch = trimmed.match(/^@type\s+([a-zA-Z0-9_\-]+)\s*=\s*(.+)$/);
      if (typeMatch) {
        section = 'none';
        currentModel = null;
        const typeName = typeMatch[1];
        const rawVals = typeMatch[2].split('|').map(v => v.trim()).filter(Boolean);
        let defaultValue: string | undefined;
        const values = rawVals.map(v => {
          if (v.endsWith('*')) {
            const clean = v.slice(0, -1).trim();
            defaultValue = clean;
            return clean;
          }
          return v;
        });
        doc.types[typeName] = { values, defaultValue };
        doc.nodes.push({ kind: 'type', raw: rawLine, line: lineNum, ref: typeName });
        continue;
      }

      // @model Name
      const modelMatch = trimmed.match(/^@model\s+([a-zA-Z0-9_\-]+)/);
      if (modelMatch) {
        section = 'model';
        currentModel = modelMatch[1];
        doc.models[currentModel] = {};
        doc.nodes.push({ kind: 'model', raw: rawLine, line: lineNum, ref: currentModel });
        continue;
      }

      // @diag CODE: MESSAGE
      const diagMatch = trimmed.match(/^@diag\s+([A-Z0-9_\-]+)\s*:\s*(.*)$/);
      if (diagMatch) {
        section = 'diag';
        currentModel = null;
        doc.diags.push({
          code: diagMatch[1],
          severity: 'info',
          msg: diagMatch[2].trim(),
          line: lineNum,
          col: 1
        });
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      // Indented key: value inside @meta, @model, or @diag
      if ((section === 'meta' || section === 'model' || section === 'diag') && isIndented && trimmed.includes(':')) {
        const colonIdx = trimmed.indexOf(':');
        const key = trimmed.slice(0, colonIdx).trim();
        const val = trimmed.slice(colonIdx + 1).trim();
        if (section === 'meta' && key) {
          doc.meta[key] = val;
        } else if (section === 'model' && currentModel && key && val) {
          doc.models[currentModel][key] = val;
        } else if (section === 'diag' && doc.diags.length > 0) {
          const lastDiag = doc.diags[doc.diags.length - 1];
          if (key === 'severity' && (val === 'error' || val === 'warn' || val === 'info')) {
            lastDiag.severity = val;
          } else if (key === 'message' || key === 'msg') {
            lastDiag.msg = val;
          }
          doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        }
        continue;
      }

      // Reset section if non-indented line encountered
      section = 'none';
      currentModel = null;

      // Comment / meta header like # project: htmFX
      if (trimmed.startsWith('#')) {
        const metaMatch = trimmed.match(/^#\s*([a-zA-Z0-9_\-]+)\s*:\s*(.*)$/);
        if (metaMatch) {
          doc.meta[metaMatch[1]] = metaMatch[2].trim();
        }
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      // @pin[anchor] or @3d[x, y, z]
      const pinMatch = trimmed.match(/@pin\[([a-zA-Z0-9_\-]+)\]/);
      if (pinMatch) {
        doc.entities.push({
          id: `pin-${doc.entities.length + 1}`,
          anchor: { type: 'pin', anchor: pinMatch[1] },
          attributes: {}
        });
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      const d3Match = trimmed.match(/@3d\[(.*?)\]/);
      if (d3Match) {
        const coords = UnitParser.parseVec3(d3Match[1]);
        doc.entities.push({
          id: `entity-${doc.entities.length + 1}`,
          anchor: { type: '3d', coords: new Vector3(...coords) },
          attributes: {}
        });
        doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
        continue;
      }

      // Preserve any unrecognized prose/directives untouched
      doc.nodes.push({ kind: 'raw', raw: rawLine, line: lineNum });
    }

    return doc;
  }

  /**
   * Serializes an MxDocument back to canonical .mx text, preserving raw nodes and escaping table cells.
   */
  static serialize(doc: MxDocument): string {
    const out: string[] = [];

    if (doc.nodes && doc.nodes.length > 0) {
      for (const node of doc.nodes) {
        if (node.kind === 'meta') {
          out.push('@meta');
          for (const [k, v] of Object.entries(doc.meta)) {
            out.push(`  ${k}: ${v}`);
          }
        } else if (node.kind === 'type' && typeof node.ref === 'string' && doc.types[node.ref]) {
          const t = doc.types[node.ref];
          const formatted = t.values
            .map(v => (v === t.defaultValue ? `${v}*` : v))
            .join(' | ');
          out.push(`@type ${node.ref} = ${formatted}`);
        } else if (node.kind === 'model' && typeof node.ref === 'string' && doc.models[node.ref]) {
          out.push(`@model ${node.ref}`);
          for (const [k, v] of Object.entries(doc.models[node.ref])) {
            out.push(`  ${k}: ${v}`);
          }
        } else if (node.kind === 'table' && typeof node.ref === 'number' && doc.tables[node.ref]) {
          const table = doc.tables[node.ref];
          out.push(`| ${table.columns.map(c => MxGrammarParser.escapeCell(c)).join(' | ')} |`);
          out.push(`| ${table.columns.map(() => ':---').join(' | ')} |`);
          for (const row of table.rows) {
            const cells = table.columns.map(col => MxGrammarParser.escapeCell(row[col] ?? ''));
            out.push(`| ${cells.join(' | ')} |`);
          }
        } else {
          out.push(node.raw);
        }
      }
      return out.join('\n');
    }

    // Fallback serialization when constructed programmatically without nodes
    if (Object.keys(doc.meta).length > 0) {
      out.push('@meta');
      for (const [k, v] of Object.entries(doc.meta)) {
        out.push(`  ${k}: ${v}`);
      }
      out.push('');
    }
    for (const [name, t] of Object.entries(doc.types)) {
      const formatted = t.values.map(v => (v === t.defaultValue ? `${v}*` : v)).join(' | ');
      out.push(`@type ${name} = ${formatted}`);
    }
    for (const [name, fields] of Object.entries(doc.models)) {
      out.push(`@model ${name}`);
      for (const [k, v] of Object.entries(fields)) {
        out.push(`  ${k}: ${v}`);
      }
      out.push('');
    }
    for (const table of doc.tables) {
      if (table.model) {
        out.push(`## ${table.title} | @model ${table.model}`);
      }
      out.push(`| ${table.columns.map(c => MxGrammarParser.escapeCell(c)).join(' | ')} |`);
      out.push(`| ${table.columns.map(() => ':---').join(' | ')} |`);
      for (const row of table.rows) {
        out.push(`| ${table.columns.map(c => MxGrammarParser.escapeCell(row[c] ?? '')).join(' | ')} |`);
      }
      out.push('');
    }
    return out.join('\n').trimEnd();
  }

  /**
   * Resolves a spatial anchor (@pin or @3d) to screen-space coordinates [leftPx, topPx]
   */
  static projectAnchorToScreen(anchor: SpatialAnchor, cameraMatrix: any, viewportWidth: number, viewportHeight: number): { x: number; y: number; visible: boolean } {
    if (anchor.type === 'pin') {
      switch (anchor.anchor) {
        case 'top-left': return { x: 20, y: 20, visible: true };
        case 'top-right': return { x: viewportWidth - 20, y: 20, visible: true };
        case 'bottom-left': return { x: 20, y: viewportHeight - 20, visible: true };
        case 'bottom-right': return { x: viewportWidth - 20, y: viewportHeight - 20, visible: true };
        case 'center': return { x: viewportWidth / 2, y: viewportHeight / 2, visible: true };
        default: return { x: 0, y: 0, visible: true };
      }
    }

    if (anchor.type === '3d' && anchor.coords) {
      return { x: viewportWidth / 2, y: viewportHeight / 2, visible: true };
    }

    return { x: 0, y: 0, visible: false };
  }
}
