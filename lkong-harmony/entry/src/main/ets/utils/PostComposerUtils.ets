import { NoticeCount, UploadedImage } from '../model/Models';
import { asRecord, hasNumericField, pickArray, pickBoolean, pickNumber, pickObject, pickString } from '../network/JsonUtils';
import { AppConfig } from './AppConfig';
import { parsePostBlocks } from './ContentUtils';

const HIGHLIGHT_COLORS: string[] = ['', '红', '橙', '黄', '绿', '青', '蓝', '紫', '粉'];
const MAX_RECENT_EMOTIONS: number = 18;
const recentEmotionIds: number[] = [];

export interface EmotionGroup {
  name: string;
  title: string;
  ids: number[];
}

export const EMOTION_GROUPS: EmotionGroup[] = [
  {
    name: 'monkey',
    title: '悠嘻猴',
    ids: [
      50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66,
      67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83
    ]
  },
  {
    name: 'monkey2',
    title: '悠嘻猴2',
    ids: [
      84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99,
      100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115
    ]
  },
  {
    name: 'onion',
    title: '洋葱头',
    ids: [
      222, 238, 243, 244, 241, 240, 235, 234, 239, 246, 237, 242,
      223, 224, 225, 226, 227, 228, 229, 230, 231, 233, 232, 283,
      256, 274, 280, 275, 292, 260, 303, 285, 265, 307, 236
    ]
  },
  {
    name: 'onion2',
    title: '洋葱头2',
    ids: [
      245, 305, 253, 261, 254, 299, 295, 271, 306, 284, 272, 291,
      251, 298, 302, 267, 273, 278, 289, 252, 269, 290, 250, 270,
      310, 281, 258, 255, 257, 277, 268, 308, 266, 279, 276, 264,
      259, 297, 218, 219, 220, 296, 309, 300, 282, 301, 263, 294,
      262, 304, 286, 293, 221
    ]
  }
];

export interface MentionRef {
  uid: number;
  name: string;
}

export interface TextEditResult {
  text: string;
  caret: number;
}

interface SlateTextLeaf {
  text: string;
}

interface SlateEmotionNode {
  type: string;
  id: number;
}

interface SlateMentionNode {
  type: string;
  uid: number;
  name: string;
}

interface SlateLinkNode {
  type: string;
  url: string;
  children: Object[];
}

interface SlateParagraphNode {
  type: string;
  children: Object[];
}

interface SlateImageNode {
  type: string;
  imageKey: string;
  width: number;
  height: number;
}

export function recordRecentEmotion(id: number): void {
  if (id < 0) {
    return;
  }
  const idx = recentEmotionIds.indexOf(id);
  if (idx >= 0) {
    recentEmotionIds.splice(idx, 1);
  }
  recentEmotionIds.unshift(id);
  if (recentEmotionIds.length > MAX_RECENT_EMOTIONS) {
    recentEmotionIds.length = MAX_RECENT_EMOTIONS;
  }
}

export function getRecentEmotions(): number[] {
  const copy: number[] = [];
  for (const id of recentEmotionIds) {
    copy.push(id);
  }
  return copy;
}

export function emotionImageUrl(id: number): string {
  return `${AppConfig.EMOTION_BASE_URL}${id}.gif`;
}

export function uploadedImageUrl(key: string): string {
  return `${AppConfig.IMAGE_BASE_URL}${key}.jpg`;
}

export function formatEmotionToken(id: number): string {
  return `[em${id}]`;
}

export function insertTextAt(text: string, caretIndex: number, insertion: string): TextEditResult {
  const safePos = Math.max(0, Math.min(text.length, caretIndex));
  const nextText = text.slice(0, safePos) + insertion + text.slice(safePos);
  return {
    text: nextText,
    caret: safePos + insertion.length
  };
}

export function removeTokenOrCharAt(text: string, caretIndex: number): TextEditResult {
  if (text.length === 0) {
    return { text: '', caret: 0 };
  }
  const safePos = Math.max(0, Math.min(text.length, caretIndex));
  if (safePos === 0) {
    return { text: text, caret: 0 };
  }
  const before = text.slice(0, safePos);
  const after = text.slice(safePos);
  const emMatch = /\[em\d+\]$/.exec(before);
  if (emMatch !== null) {
    const nextPos = safePos - emMatch[0].length;
    return { text: before.slice(0, nextPos) + after, caret: nextPos };
  }
  const imgMatch = /\[img:\d+\]$/.exec(before);
  if (imgMatch !== null) {
    const nextPos = safePos - imgMatch[0].length;
    return { text: before.slice(0, nextPos) + after, caret: nextPos };
  }
  const chars = Array.from(before);
  const removed = chars.pop();
  const removedLen = removed !== undefined ? removed.length : 1;
  const nextPos = Math.max(0, safePos - removedLen);
  return {
    text: chars.join('') + after,
    caret: nextPos
  };
}

/**
 * 删除或调序附件时，按旧 1-based 编号到新编号映射同步重编正文 `[img:N]` 占位；
 * 已被删除的独占行占位会整行移除，行内占位清除该标记。
 */
export function remapImagePlaceholders(text: string, oldToNewIndex: Map<number, number>): string {
  if (text.length === 0 || !text.includes('[img:')) {
    return text;
  }
  const normalized = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const lines = normalized.split('\n');
  const outLines: string[] = [];
  for (const line of lines) {
    const standalone = /^\s*\[img:(\d+)\]\s*$/.exec(line);
    if (standalone !== null) {
      const oldNum = Number(standalone[1]);
      const mapped = oldToNewIndex.get(oldNum);
      if (mapped !== undefined && mapped > 0) {
        outLines.push(`[img:${mapped}]`);
      }
      continue;
    }
    const replaced = line.replace(/\[img:(\d+)\]/g, (_m: string, numStr: string) => {
      const oldNum = Number(numStr);
      const mapped = oldToNewIndex.get(oldNum);
      return mapped !== undefined && mapped > 0 ? `[img:${mapped}]` : '';
    });
    outLines.push(replaced);
  }
  return outLines.join('\n');
}

export function hasPublishableContent(rawText: string, images: UploadedImage[]): boolean {
  if (rawText.trim().length > 0) {
    return true;
  }
  for (const img of images) {
    if (img.key.length > 0) {
      return true;
    }
  }
  return false;
}

/**
 * 将编辑页正文、表情 `[em{id}]`、提及 `@用户名`（需在 mentionRefs 中存在 uid 映射）、
 * 链接 `[文本](https://...)` 与内联图片占位 `[img:N]` 序列化为龙空官方 Slate JSON 块数组。
 * 若正文未使用 `[img:N]` 占位，则未被引用的附件图片依次附于文末。
 */
export function buildPostContentJson(
  rawText: string,
  images: UploadedImage[],
  mentionRefs: MentionRef[] = []
): string {
  const normalized = rawText.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const lines = normalized.split('\n');
  while (lines.length > 0 && lines[lines.length - 1].trim().length === 0) {
    lines.pop();
  }

  const dedupMentionMap = new Map<string, number>();
  for (const ref of mentionRefs) {
    if (ref.uid > 0 && ref.name.length > 0) {
      dedupMentionMap.set(ref.name, ref.uid);
    }
  }
  const sortedMentions: MentionRef[] = [];
  dedupMentionMap.forEach((uid: number, name: string) => {
    sortedMentions.push({ uid: uid, name: name });
  });
  sortedMentions.sort((a: MentionRef, b: MentionRef) => b.name.length - a.name.length);

  const usedImageIndices = new Set<number>();
  const blocks: Object[] = [];

  for (const line of lines) {
    if (!line.includes('[img:')) {
      const paragraphNode: SlateParagraphNode = {
        type: 'paragraph',
        children: parseInlineLineToSlateChildren(line, sortedMentions)
      };
      blocks.push(paragraphNode);
      continue;
    }

    const imgRegex = /\[img:(\d+)\]/g;
    let lastPos = 0;
    let imgMatch: RegExpExecArray | null = imgRegex.exec(line);
    let emittedAnyBlock = false;
    while (imgMatch !== null) {
      const idx = Number(imgMatch[1]) - 1;
      if (!isNaN(idx) && idx >= 0 && idx < images.length && images[idx].key.length > 0) {
        const beforeText = line.slice(lastPos, imgMatch.index);
        if (beforeText.trim().length > 0) {
          const beforeNode: SlateParagraphNode = {
            type: 'paragraph',
            children: parseInlineLineToSlateChildren(beforeText, sortedMentions)
          };
          blocks.push(beforeNode);
        }
        usedImageIndices.add(idx);
        const img = images[idx];
        const imageNode: SlateImageNode = {
          type: 'image',
          imageKey: img.key,
          width: img.width > 0 ? img.width : 0,
          height: img.height > 0 ? img.height : 0
        };
        blocks.push(imageNode);
        emittedAnyBlock = true;
        lastPos = imgMatch.index + imgMatch[0].length;
      }
      imgMatch = imgRegex.exec(line);
    }

    const tailText = line.slice(lastPos);
    if (!emittedAnyBlock || tailText.trim().length > 0) {
      const tailNode: SlateParagraphNode = {
        type: 'paragraph',
        children: parseInlineLineToSlateChildren(tailText, sortedMentions)
      };
      blocks.push(tailNode);
    }
  }

  for (let i = 0; i < images.length; i++) {
    if (usedImageIndices.has(i)) {
      continue;
    }
    const img = images[i];
    if (img.key.length === 0) {
      continue;
    }
    const imageNode: SlateImageNode = {
      type: 'image',
      imageKey: img.key,
      width: img.width > 0 ? img.width : 0,
      height: img.height > 0 ? img.height : 0
    };
    blocks.push(imageNode);
  }

  if (blocks.length === 0) {
    const emptyLeaf: SlateTextLeaf = { text: '' };
    const emptyParagraph: SlateParagraphNode = {
      type: 'paragraph',
      children: [emptyLeaf]
    };
    blocks.push(emptyParagraph);
  }

  return JSON.stringify(blocks);
}

function appendPlainSlice(children: Object[], text: string): void {
  if (text.length === 0) {
    return;
  }
  const leaf: SlateTextLeaf = { text: text };
  children.push(leaf);
}

function matchMentionAt(line: string, atIndex: number, sortedMentions: MentionRef[]): MentionRef | null {
  for (const ref of sortedMentions) {
    if (line.startsWith(ref.name, atIndex + 1)) {
      return ref;
    }
  }
  return null;
}

function parseInlineLineToSlateChildren(line: string, sortedMentions: MentionRef[]): Object[] {
  const children: Object[] = [];
  const tokenRegex = /\[em(\d+)\]|\[([^\]]+)\]\((https?:\/\/[^\s)]+(?:\([^\s)]*\)[^\s)]*)*)\)/g;
  let cursor = 0;

  while (cursor < line.length) {
    tokenRegex.lastIndex = cursor;
    const tokMatch = tokenRegex.exec(line);
    const tokIdx = tokMatch !== null ? tokMatch.index : -1;

    let atIdx = -1;
    let matchedMention: MentionRef | null = null;
    if (sortedMentions.length > 0) {
      let searchFrom = cursor;
      while (searchFrom < line.length) {
        const nextAt = line.indexOf('@', searchFrom);
        if (nextAt < 0 || (tokIdx >= 0 && nextAt >= tokIdx)) {
          break;
        }
        const candidate = matchMentionAt(line, nextAt, sortedMentions);
        if (candidate !== null) {
          atIdx = nextAt;
          matchedMention = candidate;
          break;
        }
        searchFrom = nextAt + 1;
      }
    }

    if (atIdx >= 0 && matchedMention !== null) {
      appendPlainSlice(children, line.slice(cursor, atIdx));
      const mentionNode: SlateMentionNode = {
        type: 'mention',
        uid: matchedMention.uid,
        name: matchedMention.name
      };
      children.push(mentionNode);
      cursor = atIdx + 1 + matchedMention.name.length;
      continue;
    }

    if (tokMatch !== null) {
      appendPlainSlice(children, line.slice(cursor, tokIdx));
      if (tokMatch[1] !== undefined) {
        const emotionId = Number(tokMatch[1]);
        if (!isNaN(emotionId) && emotionId >= 0) {
          const emotionNode: SlateEmotionNode = { type: 'emotion', id: emotionId };
          children.push(emotionNode);
        } else {
          appendPlainSlice(children, tokMatch[0]);
        }
      } else if (tokMatch[2] !== undefined && tokMatch[3] !== undefined) {
        const linkLeaf: SlateTextLeaf = { text: tokMatch[2] };
        const linkNode: SlateLinkNode = {
          type: 'link',
          url: tokMatch[3],
          children: [linkLeaf]
        };
        children.push(linkNode);
      }
      cursor = tokIdx + tokMatch[0].length;
      continue;
    }

    appendPlainSlice(children, line.slice(cursor));
    break;
  }

  if (children.length === 0) {
    const emptyLeaf: SlateTextLeaf = { text: '' };
    children.push(emptyLeaf);
  }
  return children;
}

export function formatNoticeUnreadBadge(count: number): string {
  if (count <= 0) {
    return '';
  }
  return count > 99 ? '99+' : `${count}`;
}

export function getVisibleUnreadTotal(count: NoticeCount | null): number {
  if (count === null) {
    return 0;
  }
  return (
    Math.max(0, count.noticeCount) +
    Math.max(0, count.atmeCount) +
    Math.max(0, count.rateCount) +
    Math.max(0, count.fansCount) +
    Math.max(0, count.pmCount)
  );
}

export interface EditablePostContent {
  text: string;
  images: UploadedImage[];
  mentions: MentionRef[];
  lossWarnings: string[];
}

function extractImageKeyFromUrl(rawUrl: string): string {
  const lower = rawUrl.trim().toLowerCase();
  if (!lower.startsWith('https://images.lkong.com/images/') &&
    !lower.startsWith('http://images.lkong.com/images/') &&
    !lower.startsWith('//images.lkong.com/images/')) {
    return '';
  }
  const match = /\/images\/([^./?#]+)(?:\.[a-z0-9]+)?(?:[?#]|$)/i.exec(rawUrl);
  return match !== null ? match[1] : '';
}

function extractEmotionIdFromUrl(rawUrl: string): number {
  const match = /\/bq\/em(\d+)\.gif/i.exec(rawUrl);
  if (match === null) {
    return -1;
  }
  const id = Number(match[1]);
  return isNaN(id) ? -1 : id;
}

class EditExtractState {
  lines: string[] = [];
  images: UploadedImage[] = [];
  mentions: MentionRef[] = [];
  mentionUidSet: Set<string> = new Set<string>();
  warningSet: Set<string> = new Set<string>();
  seenTextAfterImage: boolean = false;

  addWarning(label: string): void {
    this.warningSet.add(label);
  }

  addMention(uid: number, name: string): void {
    if (uid > 0 && name.length > 0 && !this.mentionUidSet.has(name)) {
      this.mentionUidSet.add(name);
      this.mentions.push({ uid: uid, name: name });
    }
  }

  addImageFromNode(rec: Record<string, Object>, attrs: Record<string, Object>, emitPlaceholder: boolean): void {
    let key = pickString(rec, ['imageKey']);
    if (key.length === 0) {
      key = pickString(attrs, ['imageKey']);
    }
    let rawUrl = pickString(rec, ['url', 'src']);
    if (rawUrl.length === 0) {
      rawUrl = pickString(attrs, ['url', 'src']);
    }
    if (key.length === 0 && rawUrl.length > 0) {
      key = extractImageKeyFromUrl(rawUrl);
    }
    if (key.length === 0) {
      this.addWarning('外链/非官方图床图片');
      return;
    }
    let width = pickNumber(rec, ['width']);
    if (width <= 0) {
      width = pickNumber(attrs, ['width']);
    }
    let height = pickNumber(rec, ['height']);
    if (height <= 0) {
      height = pickNumber(attrs, ['height']);
    }
    this.images.push({ key: key, width: width, height: height });
    if (emitPlaceholder) {
      this.lines.push(`[img:${this.images.length}]`);
    }
  }
}

function checkNodeRichWarnings(rec: Record<string, Object>, state: EditExtractState): void {
  if (
    pickBoolean(rec, ['bold']) ||
    pickBoolean(rec, ['italic']) ||
    pickBoolean(rec, ['underline']) ||
    pickBoolean(rec, ['strike', 'strikethrough']) ||
    pickBoolean(rec, ['code'])
  ) {
    state.addWarning('加粗/斜体/下划线等文字格式');
  }
  const marks = pickArray(rec, ['marks']);
  for (const rawMark of marks) {
    const mark = asRecord(rawMark);
    const mt = pickString(mark, ['type']);
    if (mt === 'bold' || mt === 'italic' || mt === 'underline' || mt === 'strike' || mt === 'strikethrough' || mt === 'code') {
      state.addWarning('加粗/斜体/下划线等文字格式');
    }
  }
}

function extractInlineNode(node: Object, state: EditExtractState): string {
  if (node === null || node === undefined) {
    return '';
  }
  if (typeof node === 'string') {
    return node;
  }
  if (Array.isArray(node)) {
    const parts: string[] = [];
    for (const item of node as Object[]) {
      parts.push(extractInlineNode(item, state));
    }
    return parts.join('');
  }
  const rec = asRecord(node);
  checkNodeRichWarnings(rec, state);
  const type = pickString(rec, ['type']);
  const attrs = pickObject(rec, ['attrs']);

  if (type === 'emotion' || type === 'emoji') {
    let eid = hasNumericField(rec, 'id') ? pickNumber(rec, ['id']) : -1;
    if (eid < 0 && hasNumericField(attrs, 'id')) {
      eid = pickNumber(attrs, ['id']);
    }
    if (eid >= 0) {
      return formatEmotionToken(eid);
    }
    let url = pickString(rec, ['url', 'src']);
    if (url.length === 0) {
      url = pickString(attrs, ['url', 'src']);
    }
    const urlId = extractEmotionIdFromUrl(url);
    return urlId >= 0 ? formatEmotionToken(urlId) : '[表情]';
  }
  if (type === 'mention') {
    let uid = pickNumber(rec, ['uid', 'id']);
    if (uid <= 0) {
      uid = pickNumber(attrs, ['id', 'uid']);
    }
    let name = pickString(rec, ['name', 'label']);
    if (name.length === 0) {
      name = pickString(attrs, ['label', 'name']);
    }
    if (name.length > 0) {
      state.addMention(uid, name);
      return `@${name}`;
    }
    return '';
  }
  if (type === 'link') {
    let url = pickString(rec, ['url', 'href']);
    if (url.length === 0) {
      url = pickString(attrs, ['url', 'href']);
    }
    const children = pickArray(rec, ['children', 'content']);
    const parts: string[] = [];
    for (const child of children) {
      parts.push(extractInlineNode(child, state));
    }
    const label = parts.join('').trim();
    if (url.length > 0 && label.length > 0 && label !== url) {
      return `[${label}](${url})`;
    }
    if (url.length > 0) {
      return `[${url}](${url})`;
    }
    return label;
  }
  if (type === 'image') {
    // 嵌套在段落/列表/引用内的图片不再静默丢失；若为被丢弃的外链图则不重复复用前图占位
    const beforeLen = state.images.length;
    state.addImageFromNode(rec, attrs, false);
    return state.images.length > beforeLen ? `\n[img:${state.images.length}]\n` : '';
  }
  if (type === 'hardBreak' || type === 'hard_break') {
    return '\n';
  }
  if (type === 'poll') {
    state.addWarning('投票卡片');
    return '';
  }
  if (type === 'video') {
    state.addWarning('视频嵌入');
    return '';
  }

  const children = pickArray(rec, ['children', 'content']);
  if (children.length > 0) {
    const parts: string[] = [];
    for (const child of children) {
      parts.push(extractInlineNode(child, state));
    }
    return parts.join('');
  }
  const text = pickString(rec, ['text']);
  // 处理 TipTap link mark
  const marks = pickArray(rec, ['marks']);
  for (const rawMark of marks) {
    const mark = asRecord(rawMark);
    if (pickString(mark, ['type']) === 'link') {
      const mAttrs = pickObject(mark, ['attrs']);
      const href = pickString(mAttrs, ['href', 'url']);
      if (href.length > 0 && text.length > 0) {
        return `[${text}](${href})`;
      }
    }
  }
  return text;
}

function collectEditableBlock(item: Object, state: EditExtractState): void {
  if (item === null || item === undefined || typeof item !== 'object') {
    return;
  }
  const rec = asRecord(item);
  const type = pickString(rec, ['type']);
  const attrs = pickObject(rec, ['attrs']);
  const children = pickArray(rec, ['children', 'content']);

  if (type === 'image') {
    state.addImageFromNode(rec, attrs, true);
    return;
  }
  if (type === 'poll') {
    state.addWarning('投票卡片');
    return;
  }
  if (type === 'video') {
    state.addWarning('视频嵌入');
    return;
  }
  if (type === 'divider' || type === 'horizontalRule' || type === 'horizontal_rule') {
    state.addWarning('分割线');
    state.lines.push('---');
    return;
  }
  if (type === 'heading' || type === 'heading-one' || type === 'heading-two' || type === 'heading-three') {
    state.addWarning('标题样式');
    state.lines.push(extractInlineNode(item, state));
    return;
  }
  if (type === 'code-block' || type === 'codeBlock' || type === 'code_block') {
    state.addWarning('代码块样式');
    if (children.length > 0) {
      for (const child of children) {
        state.lines.push(extractInlineNode(child, state));
      }
    } else {
      state.lines.push(extractInlineNode(item, state));
    }
    return;
  }
  if (type === 'blockquote' || type === 'block-quote') {
    state.addWarning('引用块样式');
    if (children.length > 0) {
      for (const child of children) {
        collectEditableBlock(child, state);
      }
    } else {
      state.lines.push(extractInlineNode(item, state));
    }
    return;
  }
  if (
    type === 'bulleted-list' || type === 'bulletList' || type === 'bullet_list' ||
    type === 'numbered-list' || type === 'orderedList' || type === 'ordered_list'
  ) {
    state.addWarning('列表排版');
    for (const child of children) {
      collectEditableBlock(child, state);
    }
    return;
  }
  if (type === 'list-item' || type === 'listItem' || type === 'list_item') {
    if (children.length > 0) {
      let hasBlockChild = false;
      for (const child of children) {
        const cRec = asRecord(child);
        const cType = pickString(cRec, ['type']);
        if (cType === 'paragraph' || cType === 'image') {
          hasBlockChild = true;
          break;
        }
      }
      if (hasBlockChild) {
        for (const child of children) {
          collectEditableBlock(child, state);
        }
      } else {
        state.lines.push(extractInlineNode(item, state));
      }
    } else {
      state.lines.push(extractInlineNode(item, state));
    }
    return;
  }

  const line = extractInlineNode(item, state);
  if (state.images.length > 0 && line.trim().length > 0) {
    state.seenTextAfterImage = true;
  }
  state.lines.push(line);
}

/**
 * 将已发布帖子的 Slate JSON（或旧帖 HTML）安全还原为 ComposePage 可编辑格式：
 * - 完整保留 `@mention`（带 uid 映射）、`[文本](url)` 链接、`[em{id}]` 表情及嵌套图片；
 * - 若图片原本夹杂在正文中间，保留 `[img:N]` 占位确保保存后不乱序；若所有图片原本都在文末，则清理末尾占位使正文清爽；
 * - 汇总任何无法无损保留的富文本/特殊节点到 `lossWarnings` 供编辑页提前预警。
 */
export function parseEditablePostContent(raw: string): EditablePostContent {
  const state = new EditExtractState();
  const trimmed = raw.trim();
  if (trimmed.length === 0) {
    return { text: '', images: [], mentions: [], lossWarnings: [] };
  }

  const first = trimmed.charAt(0);
  if (first === '[' || first === '{' || first === '"') {
    try {
      let parsed = JSON.parse(trimmed) as Object;
      if (typeof parsed === 'string') {
        const inner = (parsed as string).trim();
        if (inner.startsWith('[') || inner.startsWith('{')) {
          parsed = JSON.parse(inner) as Object;
        }
      }
      const rootNodes: Object[] = Array.isArray(parsed)
        ? (parsed as Object[])
        : pickArray(asRecord(parsed), ['content', 'children']);
      if (rootNodes.length > 0) {
        for (const item of rootNodes) {
          collectEditableBlock(item, state);
        }
        // 若图片全部在文末（没有出现在文字中间），去掉末尾 [img:N] 占位，保持用户熟悉的清爽编辑体验
        if (!state.seenTextAfterImage) {
          while (state.lines.length > 0 && /^\[img:\d+\]$/.test(state.lines[state.lines.length - 1].trim())) {
            state.lines.pop();
          }
        }
        const warnings: string[] = [];
        state.warningSet.forEach((w: string) => {
          warnings.push(w);
        });
        return {
          text: state.lines.join('\n'),
          images: state.images,
          mentions: state.mentions,
          lossWarnings: warnings
        };
      }
    } catch (error) {
      // JSON 解析失败时回退到块解析。
    }
  }

  const blocks = parsePostBlocks(raw);
  const fallbackLines: string[] = [];
  for (const blk of blocks) {
    if (blk.kind === 'image') {
      const key = extractImageKeyFromUrl(blk.imageUrl);
      if (key.length > 0) {
        state.images.push({
          key: key,
          width: blk.imageWidth,
          height: blk.imageHeight
        });
      } else {
        state.addWarning('外链/非官方图床图片');
      }
      continue;
    }
    if (blk.kind === 'poll') {
      state.addWarning('投票卡片');
      continue;
    }
    if (blk.kind === 'video') {
      state.addWarning('视频嵌入');
      continue;
    }
    const lineParts: string[] = [];
    for (const inline of blk.inlines) {
      if (inline.kind === 'emotion') {
        const eid = extractEmotionIdFromUrl(inline.url);
        lineParts.push(eid >= 0 ? formatEmotionToken(eid) : inline.text);
      } else if (inline.href.length > 0) {
        lineParts.push(`[${inline.text}](${inline.href})`);
      } else {
        lineParts.push(inline.text);
      }
    }
    fallbackLines.push(lineParts.join(''));
  }
  const warnings: string[] = [];
  state.warningSet.forEach((w: string) => {
    warnings.push(w);
  });
  return {
    text: fallbackLines.join('\n'),
    images: state.images,
    mentions: state.mentions,
    lossWarnings: warnings
  };
}

/**
 * 映射龙空官网版务与系统通知的 19 种操作描述。
 */
export function formatModifyActionText(key: string, args: Record<string, Object>): string {
  const undo = pickBoolean(args, ['undo']);
  const deadline = pickNumber(args, ['deadline']);
  const highlight = pickNumber(args, ['highlight']);
  const isSuper = pickBoolean(args, ['isSuper']);
  const toForum = pickString(args, ['toforum']);
  const num = pickNumber(args, ['num']);

  if (key === 'modifyThreadDismiss') {
    return '移除版面';
  }
  if (key === 'modifyThreadHighLight') {
    if (highlight === 0) {
      return '取消高亮';
    }
    const colorName = highlight >= 0 && highlight < HIGHLIGHT_COLORS.length && HIGHLIGHT_COLORS[highlight].length > 0
      ? HIGHLIGHT_COLORS[highlight]
      : '色';
    const base = `高亮变${colorName}`;
    return deadline > 0 ? `${base}${deadline}天` : base;
  }
  if (key === 'modifyThreadAddTags') {
    return '修改标签';
  }
  if (key === 'modifyThreadFutie') {
    const base = isSuper ? '全站浮贴' : '浮贴';
    return deadline > 0 ? `${base}${deadline}天` : base;
  }
  if (key === 'modifyThreadUnFutie') {
    return '取消浮贴';
  }
  if (key === 'modifyThreadMove') {
    return toForum.length > 0 ? `移动到${toForum}` : '移动';
  }
  if (key === 'modifyThreadTop') {
    const base = isSuper ? '全站置顶' : '置顶';
    return deadline > 0 ? `${base}${deadline}天` : base;
  }
  if (key === 'modifyThreadUnTop') {
    return '解除置顶';
  }
  if (key === 'modifyThreadRecommend') {
    return undo ? '移出精选' : '加入精选';
  }
  if (key === 'modifyThreadUpdown') {
    return undo ? '下沉' : '提升';
  }
  if (key === 'modifyThreadAward') {
    return undo ? '取消龙粮奖励' : '龙粮奖励';
  }
  if (key === 'modifyThreadDelete') {
    return '删除主题';
  }
  if (key === 'modifyThreadLock') {
    return undo ? '打开' : '关闭';
  }
  if (key === 'modifyPostWarning') {
    return undo ? '取消黄牌' : '发放黄牌';
  }
  if (key === 'modifyPostIgnore') {
    return undo ? '解除屏蔽' : '屏蔽';
  }
  if (key === 'modifyPostLockEdit') {
    return undo ? '允许编辑' : '禁止编辑';
  }
  if (key === 'modifyPostDigest') {
    return undo ? '取消精华' : '添加精华';
  }
  if (key === 'modifyPostLongjing') {
    if (num > 0) {
      return `奖励${num}龙晶`;
    }
    if (num < 0) {
      return `扣除${0 - num}龙晶`;
    }
    return '调整龙晶';
  }
  if (key === 'modifyPostCensor') {
    return '通过审核';
  }
  return '操作';
}
