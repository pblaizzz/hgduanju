'use client';

import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { ArrowRight, CaretRight, Play, Sparkle, TrendUp } from '@phosphor-icons/react';
import { fetchApi } from '@/lib/client';
import type { Catalog, ContentKind } from '@/lib/types';
import { DramaCard, ErrorState, LoadingGrid, Poster } from './common';
import { sourceHref, useLibrary, useSource } from './providers';

const kinds: { id: ContentKind; label: string }[] = [{ id: 'all', label: '推荐' }, { id: 'human', label: '真人' }, { id: 'comic', label: '漫剧' }, { id: 'ai', label: 'AI 剧' }, { id: 'film', label: '影视' }];

export function CatalogView({ view = 'home' }: { view?: 'home' | 'search' | 'rank' }) {
  const { source, ready } = useSource();
  const params = useSearchParams();
  const query = view === 'search' ? params.get('q')?.trim() || '' : '';
  const [kind, setKind] = useState<ContentKind>('all');
  const [catalog, setCatalog] = useState<Catalog | null>(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const [moreLoading, setMoreLoading] = useState(false);
  const [retry, setRetry] = useState(0);
  const [hotWords, setHotWords] = useState<string[]>([]);
  const { history } = useLibrary();
  const effectiveView = view === 'search' && !query ? 'home' : view;
  const key = `${source}:${effectiveView}:${query}:${kind}`;
  const activeKey = useRef(key);
  activeKey.current = key;
  const [loadedKey, setLoadedKey] = useState('');
  useEffect(() => {
    if (!ready) return;
    const controller = new AbortController();
    setLoading(true); setError(''); setCatalog(null); setMoreLoading(false);
    const search = new URLSearchParams({ source, view: effectiveView, q: query, kind });
    fetchApi<Catalog>(`/api/catalog?${search}`, controller.signal)
      .then((result) => { setCatalog(result); setLoadedKey(key); })
      .catch((cause) => { if (!controller.signal.aborted) setError(cause.message); })
      .finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [ready, source, effectiveView, query, kind, retry, key]);
  useEffect(() => {
    if (!ready || view !== 'search') return;
    const controller = new AbortController();
    setHotWords([]);
    fetchApi<{ items: string[] }>(`/api/catalog?view=hot&source=${source}`, controller.signal).then((result) => setHotWords(result.items)).catch(() => {});
    return () => controller.abort();
  }, [ready, source, view]);
  async function loadMore() {
    if (!catalog?.cursor || moreLoading) return;
    const requestedKey = key;
    setMoreLoading(true); setError('');
    try {
      const result = await fetchApi<Catalog>(`/api/catalog?${new URLSearchParams({ source, view: effectiveView, q: query, kind, cursor: catalog.cursor })}`);
      if (activeKey.current !== requestedKey) return;
      setCatalog((previous) => {
        if (!previous) return result;
        const seen = new Set(previous.items.map((item) => item.id));
        return { ...result, items: [...previous.items, ...result.items.filter((item) => !seen.has(item.id))] };
      });
    } catch (cause) { if (activeKey.current === requestedKey) setError((cause as Error).message); }
    finally { if (activeKey.current === requestedKey) setMoreLoading(false); }
  }
  const items = loadedKey === key ? catalog?.items || [] : [];
  const recent = history.find((record) => record.drama.source === source);
  return <div className={`page-content catalog-page ${view === 'home' ? 'home-page' : ''}`}>
    {view !== 'home' && <div className="page-heading"><h1>{view === 'rank' ? '人气榜单' : query ? `“${query}”的搜索结果` : '全部剧集'}</h1></div>}
    <div className="category-bar" aria-label="内容类型">{kinds.map((item) => <button key={item.id} className={kind === item.id ? 'selected' : ''} aria-pressed={kind === item.id} onClick={() => setKind(item.id)}>{item.label}</button>)}</div>
    {view === 'search' && hotWords.length > 0 && <div className="hot-words"><span><TrendUp size={16} />大家在搜</span>{hotWords.slice(0, 6).map((word) => <Link key={word} href={sourceHref(`/search?q=${encodeURIComponent(word)}`, source)}>{word}</Link>)}</div>}
    {view === 'home' && recent && <Link className="continue-card" href={sourceHref(`/watch/${recent.drama.id}`, source)}>
      <Poster drama={recent.drama} />
      <div className="continue-info">
        <strong>{recent.drama.title}</strong>
        <span>{recent.completed ? '已看完' : '续看'}第 {recent.episodeNumber} 集{recent.drama.episodeCount > 0 && `　共 ${recent.drama.episodeCount} 集`}</span>
      </div>
      <span className="continue-play"><Play size={17} weight="fill" /></span>
    </Link>}
    {view === 'home' && <div className="section-heading">
      <h1>{kind === 'all' ? '热门短剧' : '分类片单'}</h1>
      <Link href={sourceHref('/search', source)}>全部片库 <CaretRight size={15} /></Link>
    </div>}
    {loading || !ready ? <LoadingGrid /> : error && !catalog ? <ErrorState message={error} retry={() => setRetry((n) => n + 1)} /> : <>
      <section className="catalog-section">
        {query && <p className="result-count">找到 {items.length}{catalog?.hasMore ? '+' : ''} 部剧集</p>}
        {items.length ? <div className="poster-grid">{items.map((drama, index) => <DramaCard key={drama.id} drama={drama} index={view === 'rank' ? index : undefined} />)}</div> : <div className="empty-state"><Sparkle size={37} /><h2>还没有找到这个故事</h2><p>换个关键词，或试试其他内容类型。</p></div>}
        {error && catalog && <p className="inline-error" role="alert">{error}</p>}
        {catalog?.hasMore && catalog.cursor && <div className="load-more"><button className="button secondary" disabled={moreLoading} onClick={loadMore}>{moreLoading ? '正在加载…' : error ? '重试加载更多' : '发现更多好剧'}<ArrowRight size={17} /></button></div>}
      </section>
    </>}
  </div>;
}
