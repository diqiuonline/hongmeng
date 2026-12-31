import { BlockKind, InlineKind, PostBlock, PostInline, PostItem, ThreadImageItem } from '../model/Models';
import {
  asRecord,
  pickArray,
  pickBoolean,
  pickNumber,
  pickObject,
  pickString
} from '../network/JsonUtils';
import { AppConfig } from './AppConfig';
import { decodeHtmlEntities, stripKnownHtmlTags } from './AvatarUtils';

/**
 * 帖子正文解析与渲染：
 * 兼容龙空 Slate JSON、ProseMirror/TipTap JSON（含二次字符串转义）与旧帖 HTML。
 * 支持段落、标题、引用、代码块、分割线、列表、行内样式、动态表情、图片、投票与视频。
 */

interface JsonParseAttempt {
  ok: boolean;
  value: Object | null;
}

function emptyJsonAttempt(): JsonParseAttempt {
  const res: JsonParseAttempt = { ok: false, value: null };
  return res;
}

function hasEditorNodeKeys(rec: Record<string, Object>): boolean {
  return (
    rec['type'] !== undefined ||
    rec['children'] !== undefined ||
    rec['content'] !== undefined ||
    rec['text'] !== undefined ||
    rec['note'] !== undefined
  );
}

function isLikelyEditorJson(parsed: Object): boolean {
  if (Array.isArray(parsed)) {
    const arr = parsed as Object[];
    if (arr.length === 0) {
      return true;
    }
    const first = arr[0];
    if (first !== null && first !== undefined && typeof first === 'object' && !Array.isArray(first)) {
      return hasEditorNodeKeys(asRecord(first));
    }
    return false;
  }
  if (typeof parsed === 'object' && parsed !== null) {
    return hasEditorNodeKeys(asRecord(parsed));
  }
  return false;
}

function tryParseEditorJson(raw: string): JsonParseAttempt {
  const trimmed = raw.trim();
  if (trimmed.length === 0) {
    return emptyJsonAttempt();
  }
  const firstChar = trimmed.charAt(0);
  if (firstChar !== '[' && firstChar !== '{' && firstChar !== '"') {
    return emptyJsonAttempt();
  }
  try {
    let parsed = JSON.parse(trimmed) as Object;
    // 支持最多两层字符串转义的 JSON（例如 "\"[{\\\"type\\\":...}]\""）
    if (typeof parsed === 'string') {
      const inner = (parsed as string).trim();
      if (inner.startsWith('[') || inner.startsWith('{')) {
        parsed = JSON.parse(inner) as Object;
      } else {
        return emptyJsonAttempt();
      }
    }
    if (parsed !== null && parsed !== undefined && typeof parsed === 'object' && isLikelyEditorJson(parsed)) {
      const res: JsonParseAttempt = { ok: true, value: parsed };
      return res;
    }
  } catch (error) {
    // 非合法 JSON，交由 HTML 回退处理。
  }
  return emptyJsonAttempt();
}

export function renderPostContent(raw: string): string {
  if (raw.length === 0) {
    return '（无内容）';
  }

  const attempt = tryParseEditorJson(raw);
  if (attempt.ok && attempt.value !== null) {
    let text = renderJson(attempt.value).trim();
    if (text.length === 0) {
      const values: string[] = [];
      collectTextValues(attempt.value, values);
      text = values.join('\n').trim();
    }
    // 已成功解析为编辑器 JSON，即使内容为空也绝不把原始 JSON 泄漏给用户
    return text.length > 0 ? text.replace(/\n{3,}/g, '\n\n') : '（无内容）';
  }

  const plain = stripHtml(raw);
  return plain.length > 0 ? plain : '（无内容）';
}

function renderJson(value: Object): string {
  if (value === null || value === undefined) {
    return '';
  }
  if (Array.isArray(value)) {
    const list = value as Object[];
    const parts: string[] = [];
    for (const item of list) {
      parts.push(renderJson(item));
    }
    return parts.join('');
  }
  if (typeof value === 'string') {
    return value;
  }
  if (typeof value === 'number') {
    return String(value);
  }
  if (typeof value === 'boolean') {
    return value ? 'true' : 'false';
  }

  const node = asRecord(value);
  const type = pickString(node, ['type']);
  const text = pickString(node, ['text']);
  const attrs = asRecord(node['attrs']);
  const children = pickArray(node, ['content', 'children']);

  if (type === 'text') {
    return text;
  }
  if (type === 'hardBreak' || type === 'hard_break') {
    return '\n';
  }
  if (type === 'image') {
    let alt = pickString(node, ['alt', 'title']);
    if (alt.length === 0) {
      alt = pickString(attrs, ['alt', 'title']);
    }
    return `${alt.length > 0 ? `[图片：${alt}]` : '[图片]'}\n`;
  }
  if (type === 'mention') {
    let label = pickString(node, ['name', 'label', 'uid', 'id']);
    if (label.length === 0) {
      label = pickString(attrs, ['label', 'name', 'uid', 'id']);
    }
    return label.length > 0 ? `@${label}` : '@某人';
  }
  if (type === 'emoji' || type === 'emotion') {
    let label = pickString(node, ['name', 'code', 'emoji']);
    if (label.length === 0) {
      label = pickString(attrs, ['name', 'code', 'emoji']);
    }
    return label.length > 0 ? label : '[表情]';
  }
  if (type === 'divider' || type === 'horizontalRule' || type === 'horizontal_rule') {
    return '\n---\n';
  }
  if (type === 'video') {
    return '[视频]\n';
  }
  if (type === 'poll') {
    return '[投票]\n';
  }
  if (type === 'link') {
    const linkText = children.length > 0 ? renderChildren(children) : text;
    if (linkText.trim().length > 0) {
      return linkText;
    }
    let url = pickString(node, ['url', 'href']);
    if (url.length === 0) {
      url = pickString(attrs, ['url', 'href']);
    }
    return url;
  }

  const content = children.length > 0 ? renderChildren(children) : text;

  if (type === 'paragraph' || type === 'heading' ||
    type === 'heading-one' || type === 'heading-two' || type === 'heading-three' ||
    type === 'code-block' || type === 'codeBlock' || type === 'code_block') {
    return content + '\n';
  }
  if (type === 'blockquote' || type === 'block-quote') {
    const lines = content.trim().split('\n');
    const quoted: string[] = [];
    for (const line of lines) {
      quoted.push(`> ${line}`);
    }
    return quoted.join('\n') + '\n';
  }
  if (type === 'bulleted-list' || type === 'bulletList' || type === 'bullet_list') {
    const lines: string[] = [];
    for (const item of children) {
      lines.push(`• ${renderListItem(item)}`);
    }
    return lines.join('\n') + '\n';
  }
  if (type === 'numbered-list' || type === 'orderedList' || type === 'ordered_list') {
    const lines: string[] = [];
    let index = 1;
    for (const item of children) {
      lines.push(`${index}. ${renderListItem(item)}`);
      index++;
    }
    return lines.join('\n') + '\n';
  }
  if (type === 'list-item' || type === 'listItem' || type === 'list_item') {
    return renderListItem(value);
  }
  if (type === 'doc' || children.length > 0) {
    return content;
  }
  return text;
}

function renderChildren(children: Object[]): string {
  const parts: string[] = [];
  for (const child of children) {
    parts.push(renderJson(child));
  }
  return parts.join('');
}

function renderListItem(item: Object): string {
  const record = asRecord(item);
  const children = pickArray(record, ['content', 'children']);
  let text = renderChildren(children).trim();
  if (text.length === 0) {
    text = pickString(record, ['text']).trim();
  }
  return text.replace(/\n/g, '\n  ');
}

function collectTextValues(value: Object, output: string[]): void {
  if (value === null || value === undefined) {
    return;
  }
  if (Array.isArray(value)) {
    const list = value as Object[];
    for (const item of list) {
      collectTextValues(item, output);
    }
    return;
  }
  if (typeof value !== 'object') {
    return;
  }
  const record = value as Record<string, Object>;
  const text = pickString(record, ['text']);
  if (text.length > 0) {
    output.push(text);
  }
  const keys = Object.keys(record);
  for (const key of keys) {
    if (key === 'text') {
      continue;
    }
    const child = record[key];
    if (child !== undefined && child !== null && typeof child === 'object') {
      collectTextValues(child, output);
    }
  }
}

export function renderPostSummary(raw: string, maxLength: number = 140): string {
  const plain = renderPostContent(raw).replace(/\s+/g, ' ').trim();
  if (plain.length <= maxLength) {
    return plain;
  }
  return `${plain.slice(0, maxLength)}...`;
}

export function stripHtml(html: string): string {
  if (html.length === 0) {
    return '（无内容）';
  }

  let text = html;
  text = text.replace(/<br\s*\/?>/gi, '\n');
  text = text.replace(/<\/(?:p|div|blockquote|li|h[1-6])>/gi, '\n');
  text = stripKnownHtmlTags(text);
  text = decodeHtmlEntities(text);
  text = text.replace(/\n{3,}/g, '\n\n');
  return text.trim();
}

interface InlineStyle {
  href: string;
  bold: boolean;
  italic: boolean;
  underline: boolean;
  strike: boolean;
  code: boolean;
}

function emptyStyle(): InlineStyle {
  const style: InlineStyle = {
    href: '',
    bold: false,
    italic: false,
    underline: false,
    strike: false,
    code: false
  };
  return style;
}

function isPlainStyle(item: PostInline): boolean {
  return (
    item.href.length === 0 &&
    !item.bold &&
    !item.italic &&
    !item.underline &&
    !item.strike &&
    !item.code
  );
}

function sameStyle(item: PostInline, style: InlineStyle): boolean {
  return (
    item.href === style.href &&
    item.bold === style.bold &&
    item.italic === style.italic &&
    item.underline === style.underline &&
    item.strike === style.strike &&
    item.code === style.code
  );
}

function mergeNodeStyle(
  base: InlineStyle,
  node: Record<string, Object>,
  attrs: Record<string, Object>
): InlineStyle {
  let href = base.href;
  let bold = base.bold || pickBoolean(node, ['bold']);
  let italic = base.italic || pickBoolean(node, ['italic']);
  let underline = base.underline || pickBoolean(node, ['underline']);
  let strike = base.strike || pickBoolean(node, ['strikethrough', 'strike']);
  let code = base.code || pickBoolean(node, ['code']);

  const nodeType = pickString(node, ['type']);
  if (nodeType === 'link') {
    let rawLink = pickString(node, ['url', 'href']);
    if (rawLink.length === 0) {
      rawLink = pickString(attrs, ['url', 'href']);
    }
    const normalized = normalizeHttpUrl(rawLink);
    if (normalized.length > 0) {
      href = normalized;
    }
  }

  const marks = pickArray(node, ['marks']);
  for (const rawMark of marks) {
    const mark = asRecord(rawMark);
    const markType = pickString(mark, ['type']);
    if (markType === 'bold') {
      bold = true;
    } else if (markType === 'italic') {
      italic = true;
    } else if (markType === 'underline') {
      underline = true;
    } else if (markType === 'strike' || markType === 'strikethrough') {
      strike = true;
    } else if (markType === 'code') {
      code = true;
    } else if (markType === 'link') {
      const markAttrs = pickObject(mark, ['attrs']);
      const normalized = normalizeHttpUrl(pickString(markAttrs, ['href', 'url']));
      if (normalized.length > 0) {
        href = normalized;
      }
    }
  }

  const merged: InlineStyle = {
    href: href,
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
    code: code
  };
  return merged;
}

function parseEditorJsonToBlocks(parsed: Object): PostBlock[] {
  const blocks: PostBlock[] = [];
  const pending: PostInline[] = [];
  collectJsonBlocks(parsed, blocks, pending, BlockKind.PARAGRAPH, emptyStyle());
  flushInlines(blocks, pending, BlockKind.PARAGRAPH);
  if (blocks.length > 0) {
    return blocks;
  }

  const values: string[] = [];
  collectTextValues(parsed, values);
  const fallback = values.join('\n').replace(/\n{3,}/g, '\n\n').trim();
  if (fallback.length > 0) {
    return [createTextParagraph(fallback)];
  }
  return [createTextParagraph('（无内容）')];
}

export function parsePostBlocks(raw: string): PostBlock[] {
  if (raw.length === 0) {
    return [createTextParagraph('（无内容）')];
  }

  const attempt = tryParseEditorJson(raw);
  if (attempt.ok && attempt.value !== null) {
    return parseEditorJsonToBlocks(attempt.value);
  }

  return parseHtmlToBlocks(raw);
}

function isStrictSlateBlockNode(item: Object): boolean {
  if (item === null || item === undefined || typeof item !== 'object' || Array.isArray(item)) {
    return false;
  }
  const rec = asRecord(item);
  const type = pickString(rec, ['type']);
  if (type === 'paragraph') {
    return Array.isArray(rec['children']) || Array.isArray(rec['content']);
  }
  if (type === 'image') {
    return (
      typeof rec['imageKey'] === 'string' ||
      typeof rec['url'] === 'string' ||
      typeof rec['src'] === 'string'
    );
  }
  if (
    type === 'blockquote' || type === 'block-quote' ||
    type === 'heading' || type === 'heading-one' || type === 'heading-two' || type === 'heading-three' ||
    type === 'code-block' || type === 'codeBlock' || type === 'code_block' ||
    type === 'bulleted-list' || type === 'bulletList' || type === 'bullet_list' ||
    type === 'numbered-list' || type === 'orderedList' || type === 'ordered_list'
  ) {
    return Array.isArray(rec['children']) || Array.isArray(rec['content']) || typeof rec['text'] === 'string';
  }
  if (type === 'divider' || type === 'horizontalRule' || type === 'horizontal_rule' ||
    type === 'video' || type === 'poll') {
    return true;
  }
  return false;
}

/**
 * 严格识别形如 `[{"type":"paragraph","children":[{"text":"..."}]}]` 的 Slate 块数组，
 * 避免误伤普通聊天里用户发送的任意 JSON 代码片段。
 */
function tryParseStrictSlateArray(raw: string): Object[] | null {
  const trimmed = raw.trim();
  if (!trimmed.startsWith('[') || !trimmed.endsWith(']')) {
    return null;
  }
  try {
    const parsed = JSON.parse(trimmed) as Object;
    if (!Array.isArray(parsed)) {
      return null;
    }
    const arr = parsed as Object[];
    if (arr.length === 0) {
      return null;
    }
    for (const item of arr) {
      if (!isStrictSlateBlockNode(item)) {
        return null;
      }
    }
    return arr;
  } catch (e) {
    return null;
  }
}

function extractPurePlainTextFromBlocks(blocks: PostBlock[]): string {
  if (blocks.length === 0) {
    return '';
  }
  const lines: string[] = [];
  for (const blk of blocks) {
    if (blk.kind !== BlockKind.PARAGRAPH || blk.inlines.length === 0) {
      return '';
    }
    const parts: string[] = [];
    for (const inline of blk.inlines) {
      if (inline.kind !== InlineKind.TEXT || !isPlainStyle(inline)) {
        return '';
      }
      parts.push(inline.text);
    }
    lines.push(parts.join(''));
  }
  return lines.join('\n').trim();
}

function expandPmEmotionTokens(blocks: PostBlock[]): PostBlock[] {
  for (const blk of blocks) {
    if (blk.inlines.length === 0 || blk.kind === BlockKind.CODE_BLOCK) {
      continue;
    }
    let needsExpand = false;
    for (const inline of blk.inlines) {
      if (inline.kind === InlineKind.TEXT && !inline.code && inline.href.length === 0 && inline.text.includes('[em')) {
        needsExpand = true;
        break;
      }
    }
    if (!needsExpand) {
      continue;
    }
    const expanded: PostInline[] = [];
    for (const inline of blk.inlines) {
      if (inline.kind === InlineKind.TEXT && !inline.code && inline.href.length === 0 && inline.text.includes('[em')) {
        const style: InlineStyle = {
          href: inline.href,
          bold: inline.bold,
          italic: inline.italic,
          underline: inline.underline,
          strike: inline.strike,
          code: inline.code
        };
        appendPlainTextWithEmotions(expanded, inline.text, style);
      } else {
        expanded.push(inline);
      }
    }
    blk.inlines = expanded;
  }
  return blocks;
}

function isStandaloneImageUrl(text: string): boolean {
  if (text.includes('\n') || /\s/.test(text)) {
    return false;
  }
  const lower = text.toLowerCase();
  if (lower.startsWith('/images/') || lower.startsWith('https://images.lkong.com/images/') ||
    lower.startsWith('http://images.lkong.com/images/')) {
    return true;
  }
  return /^https?:\/\/.+\.(?:jpg|jpeg|png|gif|webp|bmp)(?:[?#].*)?$/i.test(text);
}

/**
 * 私信专用的块级解析入口：除标准 Slate JSON 与 HTML 外，兼容 sendImageMessage / 历史消息可能出现的
 * 纯 imageKey 对象、相对路径 `/images/...`、裸图片 URL、纯文本 `[emN]` 表情占位，
 * 以及被服务端 HTML 转义/包裹或二次封装的历史 Slate JSON 私信。
 */
export function parsePmMessageBlocks(raw: string): PostBlock[] {
  const trimmed = raw.trim();
  if (trimmed.length === 0) {
    return [createTextParagraph('（无内容）')];
  }
  if (isStandaloneImageUrl(trimmed)) {
    const resolved = normalizeHttpUrl(trimmed);
    if (resolved.length > 0) {
      const imgBlk = createEmptyBlock(BlockKind.IMAGE);
      imgBlk.imageUrl = resolved;
      return [imgBlk];
    }
  }
  if (trimmed.startsWith('{')) {
    try {
      const rawObj = JSON.parse(trimmed) as Object;
      if (rawObj !== null && rawObj !== undefined && typeof rawObj === 'object' && !Array.isArray(rawObj)) {
        const rec = asRecord(rawObj);
        const type = pickString(rec, ['type']);
        if (type.length === 0 && (rec['imageKey'] !== undefined || rec['url'] !== undefined || rec['src'] !== undefined)) {
          const url = resolveImageUrl(rec, asRecord(rec['attrs']));
          if (url.length > 0) {
            const imgBlk = createEmptyBlock(BlockKind.IMAGE);
            imgBlk.imageUrl = url;
            imgBlk.imageWidth = pickNumber(rec, ['width']);
            imgBlk.imageHeight = pickNumber(rec, ['height']);
            return [imgBlk];
          }
        }
      }
    } catch (e) {
      // 忽略，走常规解析。
    }
  }

  const attempt = tryParseEditorJson(raw);
  if (attempt.ok && attempt.value !== null) {
    let blocks = parseEditorJsonToBlocks(attempt.value);
    const plain = extractPurePlainTextFromBlocks(blocks);
    const innerSlate = plain.length > 0 ? tryParseStrictSlateArray(plain) : null;
    if (innerSlate !== null) {
      blocks = parseEditorJsonToBlocks(innerSlate);
    }
    return expandPmEmotionTokens(blocks);
  }

  const unescaped = decodeHtmlEntities(stripKnownHtmlTags(raw)).trim();
  const legacySlate = tryParseStrictSlateArray(unescaped);
  if (legacySlate !== null) {
    return expandPmEmotionTokens(parseEditorJsonToBlocks(legacySlate));
  }

  return parseHtmlToBlocks(raw);
}

/**
 * 私信会话列表摘要：与聊天页解析口径保持一致，正确汇总图片、表情与历史 JSON 兼容消息。
 */
export function renderPmSummary(raw: string, maxLength: number = 60): string {
  if (raw.trim().length === 0) {
    return '（图片/无内容）';
  }
  const blocks = parsePmMessageBlocks(raw);
  const parts: string[] = [];
  for (const blk of blocks) {
    if (blk.kind === BlockKind.IMAGE) {
      parts.push('[图片]');
    } else if (blk.kind === BlockKind.VIDEO) {
      parts.push('[视频]');
    } else if (blk.kind === BlockKind.POLL) {
      parts.push('[投票]');
    } else if (blk.kind === BlockKind.DIVIDER) {
      parts.push('---');
    } else {
      const lineParts: string[] = [];
      for (const inline of blk.inlines) {
        if (inline.kind === InlineKind.EMOTION) {
          lineParts.push('[表情]');
        } else if (inline.text.length > 0) {
          lineParts.push(inline.text);
        }
      }
      const line = lineParts.join('').trim();
      if (line.length > 0) {
        parts.push(line);
      }
    }
  }
  const plain = parts.join(' ').replace(/\s+/g, ' ').trim();
  if (plain.length === 0) {
    return '（无内容）';
  }
  if (plain.length <= maxLength) {
    return plain;
  }
  return `${plain.slice(0, maxLength)}...`;
}

export function extractImagesFromContent(
  contentHtml: string,
  floorLabel: string,
  authorName: string,
  pid: string = ''
): ThreadImageItem[] {
  const images: ThreadImageItem[] = [];
  const blocks = parsePostBlocks(contentHtml);
  for (const blk of blocks) {
    if (blk.kind === BlockKind.IMAGE && blk.imageUrl.length > 0) {
      images.push({
        url: blk.imageUrl,
        pid: pid,
        floor: floorLabel,
        authorName: authorName
      });
    }
  }
  return images;
}

export function extractImagesFromPosts(posts: PostItem[]): ThreadImageItem[] {
  const images: ThreadImageItem[] = [];
  for (const post of posts) {
    const floorLabel = post.floor.length > 0 ? `${post.floor} 楼` : '回复';
    const postImages = extractImagesFromContent(post.contentHtml, floorLabel, post.authorName, post.pid);
    for (const img of postImages) {
      images.push(img);
    }
  }
  return images;
}

export function extractPollIdsFromPosts(posts: PostItem[]): string[] {
  const ids: string[] = [];
  const seen = new Set<string>();
  for (const post of posts) {
    const blocks = parsePostBlocks(post.contentHtml);
    for (const blk of blocks) {
      if (blk.kind === BlockKind.POLL && blk.pollId.length > 0 && !seen.has(blk.pollId)) {
        seen.add(blk.pollId);
        ids.push(blk.pollId);
      }
    }
  }
  return ids;
}

function createEmptyBlock(kind: string): PostBlock {
  const block: PostBlock = {
    kind: kind,
    inlines: [],
    imageUrl: '',
    imageAlt: '',
    imageWidth: 0,
    imageHeight: 0,
    pollId: '',
    videoUrl: ''
  };
  return block;
}

function createTextInline(text: string, style: InlineStyle): PostInline {
  const inline: PostInline = {
    kind: InlineKind.TEXT,
    text: text,
    url: '',
    href: style.href,
    bold: style.bold,
    italic: style.italic,
    underline: style.underline,
    strike: style.strike,
    code: style.code
  };
  return inline;
}

function createTextParagraph(text: string): PostBlock {
  const block = createEmptyBlock(BlockKind.PARAGRAPH);
  block.inlines = [createTextInline(text, emptyStyle())];
  return block;
}

function appendTextInline(target: PostInline[], text: string, style: InlineStyle): void {
  if (text.length === 0) {
    return;
  }
  if (target.length > 0) {
    const last = target[target.length - 1];
    if (last.kind === InlineKind.TEXT && sameStyle(last, style)) {
      last.text = last.text + text;
      return;
    }
  }
  target.push(createTextInline(text, style));
}

function appendEmotionInline(target: PostInline[], url: string, fallbackText: string): void {
  if (url.length > 0) {
    target.push({
      kind: InlineKind.EMOTION,
      text: fallbackText,
      url: url,
      href: '',
      bold: false,
      italic: false,
      underline: false,
      strike: false,
      code: false
    });
  } else {
    appendTextInline(target, fallbackText, emptyStyle());
  }
}

function totalPendingSize(pending: PostInline[]): number {
  let total = 0;
  for (const item of pending) {
    total += item.kind === InlineKind.EMOTION ? 1 : item.text.length;
  }
  return total;
}

function hasMeaningfulInlines(inlines: PostInline[]): boolean {
  for (const item of inlines) {
    if (item.kind === InlineKind.EMOTION) {
      return true;
    }
    if (item.text.trim().length > 0) {
      return true;
    }
  }
  return false;
}

function trimLeadingTrailingNewlines(inlines: PostInline[]): void {
  while (inlines.length > 0 && inlines[0].kind === InlineKind.TEXT) {
    const trimmedStart = inlines[0].text.replace(/^\n+/, '');
    if (trimmedStart.length === 0) {
      inlines.shift();
    } else {
      inlines[0].text = trimmedStart;
      break;
    }
  }
  while (inlines.length > 0 && inlines[inlines.length - 1].kind === InlineKind.TEXT) {
    const lastIdx = inlines.length - 1;
    const trimmedEnd = inlines[lastIdx].text.replace(/\n+$/, '');
    if (trimmedEnd.length === 0) {
      inlines.pop();
    } else {
      inlines[lastIdx].text = trimmedEnd;
      break;
    }
  }
}

function flushInlines(blocks: PostBlock[], pending: PostInline[], blockKind: string): void {
  if (pending.length === 0) {
    return;
  }
  const copied: PostInline[] = [];
  for (const item of pending) {
    copied.push({
      kind: item.kind,
      text: item.text,
      url: item.url,
      href: item.href,
      bold: item.bold,
      italic: item.italic,
      underline: item.underline,
      strike: item.strike,
      code: item.code
    });
  }
  pending.length = 0;
  trimLeadingTrailingNewlines(copied);
  if (!hasMeaningfulInlines(copied)) {
    return;
  }
  const blk = createEmptyBlock(blockKind);
  blk.inlines = copied;
  blocks.push(blk);
}

function normalizeHttpUrl(rawUrl: string): string {
  const trimmed = rawUrl.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (trimmed.startsWith('//')) {
    return `https:${trimmed}`;
  }
  const lower = trimmed.toLowerCase();
  if (lower.startsWith('https://')) {
    return 'https://' + trimmed.substring(8);
  }
  if (lower.startsWith('http://')) {
    if (lower.startsWith('http://images.lkong.com/') || lower.startsWith('http://image.lkong.com/')) {
      return 'https://' + trimmed.substring(7);
    }
    return 'http://' + trimmed.substring(7);
  }
  if (lower.startsWith('/images/')) {
    return `https://images.lkong.com${trimmed}`;
  }
  if (trimmed.startsWith('/')) {
    return `https://www.lkong.com${trimmed}`;
  }
  return '';
}

function resolveImageUrl(node: Record<string, Object>, attrs: Record<string, Object>): string {
  let imageKey = pickString(node, ['imageKey']);
  if (imageKey.length === 0) {
    imageKey = pickString(attrs, ['imageKey']);
  }
  if (imageKey.length > 0) {
    return `${AppConfig.IMAGE_BASE_URL}${imageKey}.jpg`;
  }
  let url = pickString(node, ['url', 'src']);
  if (url.length === 0) {
    url = pickString(attrs, ['url', 'src']);
  }
  return normalizeHttpUrl(url);
}

function resolveEmotionUrl(node: Record<string, Object>, attrs: Record<string, Object>): string {
  let id = pickString(node, ['id']);
  if (id.length === 0) {
    id = pickString(attrs, ['id']);
  }
  if (/^\d+$/.test(id)) {
    return `${AppConfig.EMOTION_BASE_URL}${id}.gif`;
  }
  let url = pickString(node, ['url', 'src']);
  if (url.length === 0) {
    url = pickString(attrs, ['url', 'src']);
  }
  return normalizeHttpUrl(url);
}

function collectJsonBlocks(
  value: Object,
  blocks: PostBlock[],
  pending: PostInline[],
  blockKind: string,
  style: InlineStyle
): void {
  if (value === null || value === undefined) {
    return;
  }
  if (Array.isArray(value)) {
    const list = value as Object[];
    for (const item of list) {
      collectJsonBlocks(item, blocks, pending, blockKind, style);
    }
    return;
  }
  if (typeof value === 'string') {
    appendTextInline(pending, value, style);
    return;
  }
  if (typeof value === 'number') {
    appendTextInline(pending, String(value), style);
    return;
  }
  if (typeof value === 'boolean') {
    appendTextInline(pending, value ? 'true' : 'false', style);
    return;
  }

  const node = asRecord(value);
  const type = pickString(node, ['type']);
  const text = pickString(node, ['text']);
  const attrs = asRecord(node['attrs']);
  const children = pickArray(node, ['content', 'children']);
  const nextStyle = mergeNodeStyle(style, node, attrs);

  if (type === 'image') {
    flushInlines(blocks, pending, blockKind);
    const url = resolveImageUrl(node, attrs);
    let alt = pickString(node, ['alt', 'title']);
    if (alt.length === 0) {
      alt = pickString(attrs, ['alt', 'title']);
    }
    if (url.length > 0) {
      let width = pickNumber(node, ['width']);
      if (width <= 0) {
        width = pickNumber(attrs, ['width']);
      }
      let height = pickNumber(node, ['height']);
      if (height <= 0) {
        height = pickNumber(attrs, ['height']);
      }
      const imgBlk = createEmptyBlock(BlockKind.IMAGE);
      imgBlk.imageUrl = url;
      imgBlk.imageAlt = alt;
      imgBlk.imageWidth = width;
      imgBlk.imageHeight = height;
      blocks.push(imgBlk);
    } else {
      appendTextInline(pending, alt.length > 0 ? `[图片：${alt}]` : '[图片]', emptyStyle());
      flushInlines(blocks, pending, blockKind);
    }
    return;
  }

  if (type === 'emotion' || type === 'emoji') {
    const url = resolveEmotionUrl(node, attrs);
    let label = pickString(node, ['name', 'code', 'emoji']);
    if (label.length === 0) {
      label = pickString(attrs, ['name', 'code', 'emoji']);
    }
    appendEmotionInline(pending, url, label.length > 0 ? label : '[表情]');
    return;
  }

  if (type === 'text' || (type.length === 0 && node['text'] !== undefined && children.length === 0)) {
    appendTextInline(pending, text, nextStyle);
    return;
  }

  if (type === 'hardBreak' || type === 'hard_break') {
    appendTextInline(pending, '\n', style);
    return;
  }

  if (type === 'mention') {
    let label = pickString(node, ['name', 'label', 'uid', 'id']);
    if (label.length === 0) {
      label = pickString(attrs, ['label', 'name', 'uid', 'id']);
    }
    appendTextInline(pending, label.length > 0 ? `@${label}` : '@某人', nextStyle);
    return;
  }

  if (type === 'link') {
    const beforeSize = totalPendingSize(pending);
    const beforeBlocks = blocks.length;
    if (children.length > 0) {
      for (const child of children) {
        collectJsonBlocks(child, blocks, pending, blockKind, nextStyle);
      }
    }
    if (totalPendingSize(pending) === beforeSize && blocks.length === beforeBlocks) {
      let url = pickString(node, ['url', 'href']);
      if (url.length === 0) {
        url = pickString(attrs, ['url', 'href']);
      }
      if (url.length > 0) {
        appendTextInline(pending, url, nextStyle);
      }
    }
    return;
  }

  if (type === 'divider' || type === 'horizontalRule' || type === 'horizontal_rule') {
    flushInlines(blocks, pending, blockKind);
    blocks.push(createEmptyBlock(BlockKind.DIVIDER));
    return;
  }

  if (type === 'video') {
    flushInlines(blocks, pending, blockKind);
    let videoUrl = pickString(node, ['src', 'url']);
    if (videoUrl.length === 0) {
      videoUrl = pickString(attrs, ['src', 'url']);
    }
    const normalized = normalizeHttpUrl(videoUrl);
    if (normalized.length > 0) {
      const videoBlk = createEmptyBlock(BlockKind.VIDEO);
      videoBlk.videoUrl = normalized;
      blocks.push(videoBlk);
    } else {
      appendTextInline(pending, '[视频]', style);
      flushInlines(blocks, pending, blockKind);
    }
    return;
  }

  if (type === 'poll') {
    flushInlines(blocks, pending, blockKind);
    let pollId = pickString(node, ['pollid', 'id']);
    if (pollId.length === 0) {
      pollId = pickString(attrs, ['pollid', 'id']);
    }
    if (pollId.length > 0) {
      const pollBlk = createEmptyBlock(BlockKind.POLL);
      pollBlk.pollId = pollId;
      blocks.push(pollBlk);
    } else {
      appendTextInline(pending, '[投票]', style);
      flushInlines(blocks, pending, blockKind);
    }
    return;
  }

  if (type === 'blockquote' || type === 'block-quote') {
    flushInlines(blocks, pending, blockKind);
    if (children.length > 0) {
      for (const child of children) {
        collectJsonBlocks(child, blocks, pending, BlockKind.QUOTE, nextStyle);
      }
    } else if (text.length > 0) {
      appendTextInline(pending, text, nextStyle);
    }
    flushInlines(blocks, pending, BlockKind.QUOTE);
    return;
  }

  if (type === 'bulleted-list' || type === 'bulletList' || type === 'bullet_list' ||
    type === 'numbered-list' || type === 'orderedList' || type === 'ordered_list') {
    const ordered = type === 'numbered-list' || type === 'orderedList' || type === 'ordered_list';
    flushInlines(blocks, pending, blockKind);
    let index = 1;
    for (const item of children) {
      collectListItemBlocks(item, ordered ? `${index}. ` : '• ', blocks, blockKind);
      index++;
    }
    return;
  }

  if (type === 'list-item' || type === 'listItem' || type === 'list_item') {
    flushInlines(blocks, pending, blockKind);
    collectListItemBlocks(value, '• ', blocks, blockKind);
    return;
  }

  if (type === 'heading' || type === 'heading-one' || type === 'heading-two' || type === 'heading-three') {
    flushInlines(blocks, pending, blockKind);
    if (children.length > 0) {
      for (const child of children) {
        collectJsonBlocks(child, blocks, pending, BlockKind.HEADING, nextStyle);
      }
    } else if (text.length > 0) {
      appendTextInline(pending, text, nextStyle);
    }
    flushInlines(blocks, pending, BlockKind.HEADING);
    return;
  }

  if (type === 'code-block' || type === 'codeBlock' || type === 'code_block') {
    flushInlines(blocks, pending, blockKind);
    if (children.length > 0) {
      for (const child of children) {
        collectJsonBlocks(child, blocks, pending, BlockKind.CODE_BLOCK, nextStyle);
      }
    } else if (text.length > 0) {
      appendTextInline(pending, text, nextStyle);
    }
    flushInlines(blocks, pending, BlockKind.CODE_BLOCK);
    return;
  }

  if (type === 'paragraph') {
    const targetKind =
      blockKind === BlockKind.QUOTE || blockKind === BlockKind.CODE_BLOCK || blockKind === BlockKind.HEADING
        ? blockKind
        : BlockKind.PARAGRAPH;
    flushInlines(blocks, pending, blockKind);
    if (children.length > 0) {
      for (const child of children) {
        collectJsonBlocks(child, blocks, pending, targetKind, nextStyle);
      }
    } else if (text.length > 0) {
      appendTextInline(pending, text, nextStyle);
    }
    flushInlines(blocks, pending, targetKind);
    return;
  }

  if (children.length > 0) {
    for (const child of children) {
      collectJsonBlocks(child, blocks, pending, blockKind, nextStyle);
    }
    return;
  }

  if (text.length > 0) {
    appendTextInline(pending, text, nextStyle);
  }
}

function collectListItemBlocks(
  item: Object,
  prefix: string,
  blocks: PostBlock[],
  blockKind: string
): void {
  const itemPending: PostInline[] = [];
  const record = asRecord(item);
  const children = pickArray(record, ['content', 'children']);
  const directText = pickString(record, ['text']);
  if (children.length > 0) {
    const itemBlocks: PostBlock[] = [];
    for (const child of children) {
      collectJsonBlocks(child, itemBlocks, itemPending, blockKind, emptyStyle());
    }
    flushInlines(itemBlocks, itemPending, blockKind);
    if (itemBlocks.length > 0) {
      const first = itemBlocks[0];
      if (first.kind === BlockKind.PARAGRAPH || first.kind === BlockKind.QUOTE || first.kind === BlockKind.HEADING) {
        if (first.inlines.length > 0 && first.inlines[0].kind === InlineKind.TEXT && isPlainStyle(first.inlines[0])) {
          first.inlines[0].text = prefix + first.inlines[0].text;
        } else {
          first.inlines.unshift(createTextInline(prefix, emptyStyle()));
        }
      }
      for (const blk of itemBlocks) {
        blocks.push(blk);
      }
    }
  } else if (directText.length > 0) {
    appendTextInline(itemPending, prefix + directText, emptyStyle());
    flushInlines(blocks, itemPending, blockKind);
  }
}

function appendHtmlImageTag(attrsStr: string, blocks: PostBlock[], pending: PostInline[]): void {
  const src = normalizeHttpUrl(extractHtmlAttr(attrsStr, 'src'));
  const alt = extractHtmlAttr(attrsStr, 'alt');
  const isEmotion = src.includes('/bq/em') ||
    attrsStr.toLowerCase().includes('emotion') ||
    attrsStr.toLowerCase().includes('emoji');

  if (src.length > 0 && isEmotion) {
    appendEmotionInline(pending, src, '[表情]');
  } else if (src.length > 0) {
    flushInlines(blocks, pending, BlockKind.PARAGRAPH);
    const imgBlk = createEmptyBlock(BlockKind.IMAGE);
    imgBlk.imageUrl = src;
    imgBlk.imageAlt = alt;
    blocks.push(imgBlk);
  } else {
    appendTextInline(pending, alt.length > 0 ? `[图片：${alt}]` : '[图片]', emptyStyle());
  }
}

function parseHtmlToBlocks(html: string): PostBlock[] {
  const blocks: PostBlock[] = [];
  const pending: PostInline[] = [];
  const tagRegex = /<img\b([^>]*)>|<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
  let lastIndex = 0;
  let match: RegExpExecArray | null = tagRegex.exec(html);

  while (match !== null) {
    const before = html.slice(lastIndex, match.index);
    appendHtmlTextChunk(before, blocks, pending);

    if (match[1] !== undefined) {
      appendHtmlImageTag(match[1], blocks, pending);
    } else {
      const linkAttrs = match[2] !== undefined ? match[2] : '';
      const linkInner = match[3] !== undefined ? match[3] : '';
      const href = normalizeHttpUrl(extractHtmlAttr(linkAttrs, 'href'));
      const linkStyle: InlineStyle = {
        href: href,
        bold: false,
        italic: false,
        underline: false,
        strike: false,
        code: false
      };

      // 按顺序拆分 <a> 内的文本与嵌套 <img>，保持图文原有先后顺序
      const innerImgRegex = /<img\b([^>]*)>/gi;
      let innerImgMatch: RegExpExecArray | null = innerImgRegex.exec(linkInner);
      let innerLastIndex = 0;
      let hadContent = false;
      while (innerImgMatch !== null) {
        const beforeText = stripHtmlPreserveWhitespace(linkInner.slice(innerLastIndex, innerImgMatch.index));
        if (beforeText.length > 0 && beforeText.trim().length > 0) {
          hadContent = true;
          appendPlainTextWithEmotions(pending, beforeText, linkStyle);
        }
        hadContent = true;
        appendHtmlImageTag(innerImgMatch[1], blocks, pending);
        innerLastIndex = innerImgMatch.index + innerImgMatch[0].length;
        innerImgMatch = innerImgRegex.exec(linkInner);
      }
      if (innerLastIndex < linkInner.length) {
        const tailText = stripHtmlPreserveWhitespace(linkInner.slice(innerLastIndex));
        if (tailText.length > 0 && tailText.trim().length > 0) {
          hadContent = true;
          appendPlainTextWithEmotions(pending, tailText, linkStyle);
        }
      }
      if (!hadContent && href.length > 0) {
        appendTextInline(pending, href, linkStyle);
      }
    }

    lastIndex = match.index + match[0].length;
    match = tagRegex.exec(html);
  }

  if (lastIndex < html.length) {
    appendHtmlTextChunk(html.slice(lastIndex), blocks, pending);
  }
  flushInlines(blocks, pending, BlockKind.PARAGRAPH);

  if (blocks.length === 0) {
    return [createTextParagraph('（无内容）')];
  }
  return blocks;
}

function appendPlainTextWithEmotions(pending: PostInline[], text: string, style: InlineStyle): void {
  if (text.length === 0) {
    return;
  }
  if (style.href.length > 0 || !text.includes('[em')) {
    appendTextInline(pending, text, style);
    return;
  }
  const regex = /\[em(\d+)\]/g;
  let lastIndex = 0;
  let match: RegExpExecArray | null = regex.exec(text);
  while (match !== null) {
    if (match.index > lastIndex) {
      appendTextInline(pending, text.slice(lastIndex, match.index), style);
    }
    const id = match[1];
    appendEmotionInline(pending, `${AppConfig.EMOTION_BASE_URL}${id}.gif`, match[0]);
    lastIndex = match.index + match[0].length;
    match = regex.exec(text);
  }
  if (lastIndex < text.length) {
    appendTextInline(pending, text.slice(lastIndex), style);
  }
}

function appendHtmlTextChunk(chunk: string, blocks: PostBlock[], pending: PostInline[]): void {
  if (chunk.length === 0) {
    return;
  }
  const hasBlockBreak = /<\/(?:p|div|blockquote|li|h[1-6])>|<br\s*\/?>/i.test(chunk);
  const plain = stripHtmlPreserveWhitespace(chunk);
  if (plain.length === 0) {
    if (hasBlockBreak && pending.length > 0) {
      flushInlines(blocks, pending, BlockKind.PARAGRAPH);
    }
    return;
  }
  const baseStyle = emptyStyle();
  if (!plain.includes('\n')) {
    appendPlainTextWithEmotions(pending, plain, baseStyle);
    return;
  }
  const parts = plain.split('\n');
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i];
    if (part.trim().length > 0) {
      appendPlainTextWithEmotions(pending, part, baseStyle);
    }
    if (i < parts.length - 1) {
      flushInlines(blocks, pending, BlockKind.PARAGRAPH);
    }
  }
}

function stripHtmlPreserveWhitespace(html: string): string {
  let text = html;
  text = text.replace(/<br\s*\/?>/gi, '\n');
  text = text.replace(/<\/(?:p|div|blockquote|li|h[1-6])>/gi, '\n');
  text = stripKnownHtmlTags(text);
  text = decodeHtmlEntities(text);
  return text.replace(/\n{3,}/g, '\n\n');
}

function extractHtmlAttr(attrs: string, name: string): string {
  const regex = new RegExp(`(?:^|\\s)${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, 'i');
  const match = regex.exec(attrs);
  if (match === null) {
    return '';
  }
  if (match[1] !== undefined) {
    return decodeHtmlEntities(match[1]);
  }
  if (match[2] !== undefined) {
    return decodeHtmlEntities(match[2]);
  }
  if (match[3] !== undefined) {
    return decodeHtmlEntities(match[3]);
  }
  return '';
}
