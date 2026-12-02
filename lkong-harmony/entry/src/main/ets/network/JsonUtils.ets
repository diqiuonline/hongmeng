/**
 * GraphQL 响应与编辑器 JSON 是动态结构，ArkTS 静态类型无法预先覆盖所有可选字段。
 * 这些工具函数把 Object 安全地收敛为 Record<string, Object>，并提供容错取值。
 */

export function asRecord(value: Object | undefined): Record<string, Object> {
  if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) {
    return {};
  }
  return value as Record<string, Object>;
}

export function asArray(value: Object | undefined): Object[] {
  if (value === undefined || value === null) {
    return [];
  }
  if (Array.isArray(value)) {
    return value as Object[];
  }
  return [];
}

/**
 * 按备选键顺序取值：若前一个键为空字符串，会继续尝试后续备选键，避免阻断回退链。
 */
export function pickString(record: Record<string, Object>, keys: string[]): string {
  for (const key of keys) {
    const value = record[key];
    if (value === undefined || value === null) {
      continue;
    }
    if (typeof value === 'string') {
      if (value.length > 0) {
        return value;
      }
      continue;
    }
    if (typeof value === 'number') {
      if (isFinite(value)) {
        return String(value);
      }
      continue;
    }
    if (typeof value === 'boolean') {
      return value ? 'true' : 'false';
    }
  }
  return '';
}

export function pickNumber(record: Record<string, Object>, keys: string[]): number {
  for (const key of keys) {
    const value = record[key];
    if (value === undefined || value === null) {
      continue;
    }
    if (typeof value === 'number') {
      if (isFinite(value)) {
        return value;
      }
      continue;
    }
    if (typeof value === 'string') {
      const trimmed = value.trim();
      if (trimmed.length === 0) {
        continue;
      }
      const parsed = Number(trimmed);
      if (isFinite(parsed)) {
        return parsed;
      }
    }
  }
  return 0;
}

export function hasNumericField(record: Record<string, Object>, key: string): boolean {
  const value = record[key];
  if (value === undefined || value === null) {
    return false;
  }
  if (typeof value === 'number') {
    return isFinite(value);
  }
  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (trimmed.length === 0) {
      return false;
    }
    return isFinite(Number(trimmed));
  }
  return false;
}

export function pickBoolean(record: Record<string, Object>, keys: string[]): boolean {
  for (const key of keys) {
    const value = record[key];
    if (value === undefined || value === null) {
      continue;
    }
    if (typeof value === 'boolean') {
      return value;
    }
    if (typeof value === 'number') {
      return value !== 0;
    }
    if (typeof value === 'string') {
      const normalized = value.trim().toLowerCase();
      if (normalized.length === 0) {
        continue;
      }
      return normalized === '1' || normalized === 'true' || normalized === 'yes';
    }
  }
  return false;
}

export function pickObject(record: Record<string, Object>, keys: string[]): Record<string, Object> {
  for (const key of keys) {
    const value = record[key];
    if (value !== undefined && value !== null && typeof value === 'object' && !Array.isArray(value)) {
      return value as Record<string, Object>;
    }
  }
  return {};
}

export function pickArray(record: Record<string, Object>, keys: string[]): Object[] {
  for (const key of keys) {
    const value = record[key];
    if (Array.isArray(value)) {
      return value as Object[];
    }
  }
  return [];
}
