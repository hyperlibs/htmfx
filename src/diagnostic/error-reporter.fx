/**
 * htmFX Structured Machine-Parseable Diagnostic Reporter (.fx)
 * Emits standardized .mx error descriptors (@diag) and SARIF 2.1.0 payloads
 * with confidence and safe_replacement aligned with HMLR docs/DIAGNOSTICS.md.
 */

export interface DiagnosticError {
  code: string;
  type: 'SYNTAX_ERROR' | 'RUNTIME_ERROR' | 'WEBGL_ERROR' | 'DIRECTIVE_ERROR' | 'PHYSICS_ERROR';
  severity?: 'error' | 'warning' | 'note';
  description: string;
  culprit: string;
  fix_suggestion: string;
  safe_replacement?: string;
  confidence?: number;
  timestamp: string;
}

export interface SarifLog {
  $schema: string;
  version: '2.1.0';
  runs: Array<{
    tool: {
      driver: {
        name: string;
        version: string;
        informationUri: string;
      };
    };
    results: Array<{
      ruleId: string;
      level: 'error' | 'warning' | 'note';
      message: { text: string };
      locations: Array<{
        physicalLocation: {
          artifactLocation: { uri: string };
        };
      }>;
      properties: {
        type: string;
        culprit: string;
        fix_suggestion: string;
        safe_replacement: string;
        confidence: number;
        timestamp: string;
      };
    }>;
  }>;
}

export class ErrorReporter {
  /**
   * Formats a diagnostic error into native .mx format
   */
  static formatMx(error: DiagnosticError): string {
    const lines = [
      `@diag ${error.code}`,
      `  type: ${error.type}`,
      `  severity: ${error.severity || 'error'}`,
      `  description: ${error.description}`,
      `  culprit: ${error.culprit}`,
      `  fix_suggestion: ${error.fix_suggestion}`,
      `  safe_replacement: ${error.safe_replacement ?? error.fix_suggestion}`,
      `  confidence: ${error.confidence ?? 0.9}`,
      `  timestamp: ${error.timestamp}`
    ];
    return lines.join('\n');
  }

  /**
   * Formats one or more diagnostics as a canonical SARIF 2.1.0 payload
   */
  static toSarif(errors: DiagnosticError | DiagnosticError[]): SarifLog {
    const list = Array.isArray(errors) ? errors : [errors];
    return {
      $schema: 'https://raw.githubusercontent.com/oasis-tcs/sarif-spec/master/Schemata/sarif-schema-2.1.0.json',
      version: '2.1.0',
      runs: [
        {
          tool: {
            driver: {
              name: 'htmfx',
              version: '1.2.0',
              informationUri: 'https://github.com/hyperlibs/htmfx'
            }
          },
          results: list.map(err => ({
            ruleId: err.code,
            level: err.severity || 'error',
            message: { text: err.description },
            locations: [
              {
                physicalLocation: {
                  artifactLocation: { uri: err.culprit || 'unknown' }
                }
              }
            ],
            properties: {
              type: err.type,
              culprit: err.culprit,
              fix_suggestion: err.fix_suggestion,
              safe_replacement: err.safe_replacement ?? err.fix_suggestion,
              confidence: err.confidence ?? 0.9,
              timestamp: err.timestamp
            }
          }))
        }
      ]
    };
  }

  /**
   * Emits and logs a native .mx diagnostic block
   */
  static emit(
    code: string,
    type: DiagnosticError['type'],
    description: string,
    culprit: string,
    fix_suggestion: string,
    options?: { severity?: DiagnosticError['severity']; safe_replacement?: string; confidence?: number }
  ): DiagnosticError {
    const error: DiagnosticError = {
      code,
      type,
      severity: options?.severity ?? 'error',
      description,
      culprit,
      fix_suggestion,
      safe_replacement: options?.safe_replacement ?? fix_suggestion,
      confidence: options?.confidence ?? 0.9,
      timestamp: new Date().toISOString()
    };

    const mxBlock = ErrorReporter.formatMx(error);
    console.error(`[htmFX::DIAGNOSTIC]\n${mxBlock}`);
    return error;
  }

  /**
   * Parses raw .mx diagnostic strings back into typed DiagnosticError
   */
  static parseMx(raw: string): DiagnosticError | null {
    const lines = raw.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
    if (!lines.length) return null;

    const diagHeader = lines[0].match(/^@diag\s+([a-zA-Z0-9_\-]+)/);
    if (!diagHeader) return null;

    const code = diagHeader[1];
    const data: Record<string, string> = {};

    for (let i = 1; i < lines.length; i++) {
      const line = lines[i];
      if (line.includes(':')) {
        const [k, ...v] = line.split(':');
        data[k.trim()] = v.join(':').trim();
      }
    }

    const parsedConfidence = data['confidence'] !== undefined ? Number(data['confidence']) : undefined;

    return {
      code,
      type: (data['type'] || 'RUNTIME_ERROR') as DiagnosticError['type'],
      severity: (data['severity'] as DiagnosticError['severity']) || 'error',
      description: data['description'] || '',
      culprit: data['culprit'] || '',
      fix_suggestion: data['fix_suggestion'] || '',
      safe_replacement: data['safe_replacement'] || data['fix_suggestion'] || '',
      confidence: Number.isFinite(parsedConfidence) ? parsedConfidence : 0.9,
      timestamp: data['timestamp'] || new Date().toISOString()
    };
  }
}
