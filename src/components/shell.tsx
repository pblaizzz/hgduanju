'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { ArrowUpRight, BookmarkSimple, CaretRight, ClockCounterClockwise, Compass, ArrowsLeftRight, MagnifyingGlass, Play, SquaresFour, Trophy, X } from '@phosphor-icons/react';
import { fetchApi } from '@/lib/client';
import { sourceHref, useSource } from './providers';

const navigation = [
  { href: '/', label: '发现', icon: Compass },
  { href: '/ranking', label: '榜单', icon: Trophy },
  { href: '/search', label: '片库', icon: SquaresFour },
  { href: '/library', label: '收藏', icon: BookmarkSimple },
  { href: '/history', label: '记录', icon: ClockCounterClockwise },
];

export function AppShell({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const { source, changeSource } = useSource();
  const watching = pathname.startsWith('/watch/');
  return <div className={`app-shell ${watching ? 'is-watching' : ''}`}>
    <a className="skip-link" href="#main">跳至主要内容</a>
    <header className="topbar">
      <Link className="brand" href={sourceHref('/', source)} aria-label="片刻剧场首页">
        <span className="brand-mark"><Play weight="fill" size={18} /></span>片刻剧场
      </Link>
      <nav aria-label="主要导航" className="navigation">
        {navigation.map(({ href, label, icon: Icon }) => <Link href={sourceHref(href, source)} key={href} aria-current={pathname === href ? 'page' : undefined}>
          <Icon size={22} weight={pathname === href ? 'fill' : 'regular'} />{label}
        </Link>)}
      </nav>
      <SearchBox />
      <Link className="history-link" href={sourceHref('/history', source)} aria-label="观看记录"><ClockCounterClockwise size={24} /></Link>
    </header>
    {source === 'demo' && <p className="demo-notice">体验片单仅展示示例剧集，播放 Blender 开放样片</p>}
    <main id="main" tabIndex={-1}>{children}</main>
    <footer className="footer">
      <button className="source-switch" onClick={() => changeSource(source === 'live' ? 'demo' : 'live')}>
        <ArrowsLeftRight size={17} />切换到{source === 'live' ? '体验' : '红果'}片单
      </button>
      {!watching && <span>进度保存在当前浏览器</span>}
      <a href="https://github.com/beilunyang/openhongguo" target="_blank" rel="noreferrer">OpenHongguo <ArrowUpRight size={13} /></a>
    </footer>
  </div>;
}

function SearchBox() {
  const { source, ready } = useSource();
  const router = useRouter();
  const [query, setQuery] = useState('');
  const [suggestions, setSuggestions] = useState<string[]>([]);
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!ready || query.trim().length < 1) return;
    const controller = new AbortController();
    const timer = setTimeout(() => {
      fetchApi<{ items: string[] }>(`/api/catalog?view=suggest&source=${source}&q=${encodeURIComponent(query)}`, controller.signal)
        .then((result) => setSuggestions(result.items)).catch(() => setSuggestions([]));
    }, 300);
    return () => { clearTimeout(timer); controller.abort(); };
  }, [query, source, ready]);
  useEffect(() => {
    function outside(event: MouseEvent) { if (!ref.current?.contains(event.target as Node)) setOpen(false); }
    document.addEventListener('click', outside);
    return () => document.removeEventListener('click', outside);
  }, []);
  function search(value: string) {
    if (!value.trim()) return;
    setQuery(value); setOpen(false);
    router.push(sourceHref(`/search?q=${encodeURIComponent(value.trim())}`, source));
  }
  function submit(event: FormEvent) { event.preventDefault(); search(query); }
  return <div className="search-box-wrap" ref={ref}><form onSubmit={submit} className="search-box" role="search"><button type="submit" aria-label="搜索"><MagnifyingGlass size={19} /></button><label className="sr-only" htmlFor="global-search">搜索剧名或关键词</label><input id="global-search" autoComplete="off" placeholder="搜索剧名" enterKeyHint="search" value={query} onFocus={() => setOpen(true)} onChange={(event) => { setQuery(event.target.value); setSuggestions([]); setOpen(true); }} onKeyDown={(event) => { if (event.key === 'Escape') setOpen(false); }} />{query && <button type="button" onClick={() => { setQuery(''); setSuggestions([]); }} aria-label="清空搜索"><X size={15} /></button>}</form>{open && query.trim() && suggestions.length > 0 && <div className="search-suggestions" aria-label="搜索建议">{suggestions.map((item) => <button key={item} onClick={() => search(item)}><MagnifyingGlass size={16} />{item}<CaretRight size={14} /></button>)}</div>}</div>;
}
