<script setup lang="ts">
import { ref, useId, watch } from 'vue'
import type { RouteLocationRaw } from 'vue-router'
import type { Book, BookStatus } from '../types/book'
import BookCard from './BookCard.vue'
import { moveDirection, type MoveDirection } from '../lib/keyboardMove'

// ボードの 1 カラム（読みたい / 読書中 / 読了）：見出し・件数・カード一覧・「もっと見る」・ドロップ先。
// 見出しの右（読了カラムの並び替えなど）は header-actions スロットに親が入れる。titleTo を渡すと見出し（名前と件数）がその画面へのリンクになる
const props = withDefaults(
  defineProps<{
    status: BookStatus
    title: string
    items: Book[]
    total: number
    hasMore: boolean
    loadingMore: boolean
    draggingId: number | null // ドラッグ中のカード（半透明にする）
    filtered?: boolean // 絞り込んで取った一覧か（0 件の文言を変える）
    titleTo?: RouteLocationRaw // 見出しを押したときに開く画面（読了カラム → 読了一覧）
    titleLinkLabel?: string // そのリンクの説明（マウスを乗せる・キーボードで選ぶと吹き出しで出す）
  }>(),
  { filtered: false, titleTo: undefined, titleLinkLabel: undefined },
)
const emit = defineEmits<{
  open: [book: Book] // カードをクリック / Enter / Space
  'card-dragstart': [event: DragEvent, book: Book]
  'card-dragend': []
  drop: [index: number] // このカラムの何番目に落とされたか（移動中のカード自身は数えない）
  'card-move': [book: Book, direction: MoveDirection] // Option ＋ 矢印キー（キーボードでの並び替え・段の移動）
  'load-more': []
}>()
// 見出しのリンクの吹き出しと、リンクを結ぶ id（読み上げで説明として読まれる）
const tooltipId = useId()
// 段（section）の名前を見出しから取る（読み上げで「読みたい、領域」のように伝わる）
const headingId = useId()
// カードの読み上げに添える操作の案内（画面には出さない。hidden でも aria-describedby からは読まれる）
const moveHintId = useId()

function onCardKeydown(event: KeyboardEvent, book: Book) {
  const direction = moveDirection(event)
  if (!direction) return
  event.preventDefault()
  emit('card-move', book, direction)
}

const dragOver = ref(false)
const sectionEl = ref<HTMLElement | null>(null)

// ドラッグが終わったら（キャンセルも含む）強調表示を消す
watch(
  () => props.draggingId,
  (id) => {
    if (id === null) dragOver.value = false
  },
)

// ドロップ位置（カーソル Y）から、移動カードを除いた挿入インデックスを求める
function dropIndex(movedId: number | null, clientY: number): number {
  const cardEls = Array.from(sectionEl.value?.querySelectorAll<HTMLElement>('.card') ?? [])
  let index = 0
  for (let i = 0; i < cardEls.length; i++) {
    const book = props.items[i]
    if (!book || book.id === movedId) continue // 移動中のカード自身は無視
    const rect = cardEls[i].getBoundingClientRect()
    if (clientY < rect.top + rect.height / 2) break
    index++
  }
  return index
}

function onDrop(event: DragEvent) {
  dragOver.value = false
  emit('drop', dropIndex(props.draggingId, event.clientY))
}
</script>

<template>
  <section
    ref="sectionEl"
    class="column"
    :aria-labelledby="headingId"
    :class="{ 'drag-over': dragOver }"
    :data-status="status"
    @dragover.prevent="dragOver = true"
    @dragleave="dragOver = false"
    @drop.prevent="onDrop"
  >
    <div class="column-header">
      <!-- 説明はブラウザ標準の title（出るまで 1 秒ほど待つ・変えられない）ではなく、自前の吹き出しで 0.2 秒後に出す -->
      <!-- 見出し（h2）にして、読み上げソフトの見出しの一覧から段へ飛べるようにする -->
      <h2 :id="headingId" class="column-heading">
        <RouterLink
          v-if="titleTo"
          :to="titleTo"
          class="column-title-link"
          :aria-describedby="titleLinkLabel ? tooltipId : undefined"
        >
          <span class="column-title">{{ title }}</span>
          <span class="column-count">{{ total }}<span class="visually-hidden">冊</span></span>
          <span v-if="titleLinkLabel" :id="tooltipId" role="tooltip" class="title-tooltip">
            {{ titleLinkLabel }}
          </span>
        </RouterLink>
        <template v-else>
          <span class="column-title">{{ title }}</span>
          <span class="column-count">{{ total }}<span class="visually-hidden">冊</span></span>
        </template>
      </h2>
      <slot name="header-actions" />
    </div>
    <div class="card-list">
      <BookCard
        v-for="book in items"
        :key="book.id"
        :book="book"
        draggable="true"
        role="button"
        tabindex="0"
        :aria-label="`${book.title} を編集`"
        :hint-id="moveHintId"
        :data-book-id="book.id"
        :class="{ dragging: draggingId === book.id }"
        @dragstart="emit('card-dragstart', $event, book)"
        @dragend="emit('card-dragend')"
        @click="emit('open', book)"
        @keydown.enter="emit('open', book)"
        @keydown.space.prevent="emit('open', book)"
        @keydown="onCardKeydown($event, book)"
      />
      <span :id="moveHintId" hidden>{{
        status === 'finished'
          ? 'Option と左右の矢印キーで段を移動できます'
          : 'Option と矢印キーで移動できます'
      }}</span>
      <p v-if="items.length === 0" class="column-empty">
        {{ filtered ? '当てはまる本はありません' : 'まだありません' }}
      </p>
      <button
        v-if="hasMore"
        type="button"
        class="load-more-btn"
        :disabled="loadingMore"
        @click="emit('load-more')"
      >
        {{ loadingMore ? '読み込み中…' : `もっと見る（残り ${total - items.length} 件）` }}
      </button>
    </div>
  </section>
</template>

<style scoped>
.column {
  background: #ebecf0;
  border-radius: 10px;
  padding: 10px;
  min-height: 120px;
  border-top: 3px solid var(--col-accent, var(--border));
}
.column[data-status='want_to_read'] {
  --col-accent: var(--col-want);
  --col-badge: var(--col-want-strong);
}
.column[data-status='reading'] {
  --col-accent: var(--col-reading);
  --col-badge: var(--col-reading-strong);
}
.column[data-status='finished'] {
  --col-accent: var(--col-finished);
  --col-badge: var(--col-finished-strong);
}

.column-header {
  display: flex;
  align-items: baseline;
  gap: 8px;
  padding: 4px 6px 10px;
}
/* 見出し（h2）の既定の大きさ・余白を消し、今までの見た目（題名と件数を横に並べる）のまま */
.column-heading {
  display: inline-flex;
  align-items: baseline;
  gap: 8px;
  margin: 0;
  font-size: inherit;
  font-weight: inherit;
}
.column-title {
  font-size: 14px;
  font-weight: 700;
}
/* 見出しのリンク（読了 → 読了一覧）。見た目は普通の見出しのまま、マウスを乗せると名前に下線 */
.column-title-link {
  position: relative;
  display: inline-flex;
  align-items: baseline;
  gap: 8px;
  color: inherit;
  text-decoration: none;
}
.column-title-link:hover .column-title {
  text-decoration: underline;
}
.column-title-link:focus-visible {
  outline: 2px solid var(--primary);
  outline-offset: 2px;
  border-radius: 4px;
}
/* 見出しのリンクの説明（吹き出し）。見出しの上に出す（右は並び替えがあり、重なって隠すため）。
   マウスを乗せる・キーボードで選ぶと 0.2 秒後に出す（通り過ぎただけでは出さない） */
.title-tooltip {
  position: absolute;
  bottom: calc(100% + 6px);
  left: 0;
  z-index: 10;
  padding: 4px 8px;
  border-radius: 4px;
  /* 色は件数バッジと同じカラムの色（読了＝濃い緑） */
  background: var(--col-badge, var(--text));
  color: #fff;
  font-size: 12px;
  font-weight: 600;
  white-space: nowrap;
  pointer-events: none;
  opacity: 0;
  visibility: hidden;
  transition:
    opacity 0.1s,
    visibility 0.1s;
}
.column-title-link:hover .title-tooltip,
.column-title-link:focus-visible .title-tooltip {
  opacity: 1;
  visibility: visible;
  transition-delay: 0.2s;
}
/* 件数バッジ：カラムの線と同じ色味の地に白い太字 */
.column-count {
  font-size: 12px;
  font-weight: 600;
  color: #fff;
  background: var(--col-badge, var(--text-sub));
  border-radius: 999px;
  padding: 1px 8px;
}

.card-list {
  display: flex;
  flex-direction: column;
  gap: 8px;
  min-height: 40px;
}

/* ドラッグ&ドロップの視覚フィードバック */
.column.drag-over .card-list {
  outline: 2px dashed var(--col-accent);
  outline-offset: 2px;
  border-radius: 6px;
}
.card-list :deep(.card) {
  cursor: grab;
}
.card-list :deep(.card.dragging) {
  opacity: 0.5;
  cursor: grabbing;
}

.load-more-btn {
  width: 100%;
  padding: 8px;
  border: 1px dashed var(--border);
  border-radius: 6px;
  background: transparent;
  color: var(--text-sub);
  font: inherit;
  font-size: 13px;
  cursor: pointer;
}
.load-more-btn:hover:not(:disabled) {
  background: var(--surface);
}
.load-more-btn:disabled {
  cursor: default;
}
.column-empty {
  color: var(--text-sub);
  font-size: 13px;
  padding: 6px;
}
</style>
