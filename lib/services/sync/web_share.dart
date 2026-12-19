import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import 'sync_files.dart';
import 'sync_identity.dart';
import 'sync_store.dart';

/// The words of the page, in the language of the app.
@immutable
class WebShareTexts {
  const WebShareTexts({
    required this.language,
    required this.title,
    required this.intro,
    required this.songs,
    required this.recordings,
    required this.projects,
    required this.files,
    required this.empty,
    required this.save,
    required this.send,
    required this.sendHint,
    required this.sending,
    required this.sent,
    required this.failed,
  });

  final String language;
  final String title;
  final String intro;
  final String songs;
  final String recordings;
  final String projects;
  final String files;
  final String empty;
  final String save;
  final String send;
  final String sendHint;
  final String sending;
  final String sent;
  final String failed;

  Map<String, String> toJson() => {
    'songs': songs,
    'recordings': recordings,
    'projects': projects,
    'files': files,
    'empty': empty,
    'save': save,
    'sending': sending,
    'sent': sent,
    'failed': failed,
  };
}

/// Colours of the page by name (`bg`, `surface`, `line`, `text`, `dim`,
/// `accent`, `on`), as CSS writes them.
typedef WebShareColors = Map<String, String>;

/// A page for the browser of a phone that does not have the app: listen to
/// the songs, save them, and send files here.
///
/// A browser would warn of our own certificate, so this is plain HTTP: the
/// address holds a new secret every time, and the page is only there from
/// when the user switches it on until it is switched off or the app ends. It
/// can add files but not change or delete one.
class WebShare {
  WebShare._(this._http, this._store, this._token, this._page, this._onArrived);

  final HttpServer _http;
  final SyncStore _store;
  final String _token;
  final List<int> _page;
  final void Function(String path)? _onArrived;

  static const maxUpload = 4 * 1024 * 1024 * 1024;

  /// The folders that can be seen, in the order of the page.
  static const folders = [SyncFolder.exports, SyncFolder.recordings, SyncFolder.projects, SyncFolder.shared];

  static Future<WebShare> start({
    required SyncStore store,
    required WebShareTexts texts,
    required WebShareColors dark,
    required WebShareColors light,
    int port = 0,
    Object? address,
    void Function(String path)? onArrived,
  }) async {
    final where = address ?? InternetAddress.anyIPv4;
    HttpServer http;
    try {
      http = await HttpServer.bind(where, port);
    } on SocketException {
      if (port == 0) rethrow;
      http = await HttpServer.bind(where, 0);
    }
    http.serverHeader = null;
    final page = utf8.encode(_html(texts, dark, light));
    final share = WebShare._(http, store, randomToken(16), page, onArrived);
    http.listen((r) => unawaited(share._serve(r)), onError: (Object _) {});
    return share;
  }

  int get port => _http.port;

  /// The address of the page, for the device at [host].
  String linkAt(String host) => 'http://$host:$port/$_token/';

  Future<void> close() => _http.close(force: true);

  Future<void> _serve(HttpRequest r) async {
    final out = r.response;
    try {
      final parts = r.uri.pathSegments;
      if (parts.length < 2 || !sameSecret(_token, parts.first)) return await _end(out, HttpStatus.notFound);
      out.headers
        ..set('X-Content-Type-Options', 'nosniff')
        // The address is a secret.
        ..set('Referrer-Policy', 'no-referrer')
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      switch ((r.method, parts.skip(1).join('/'))) {
        case ('GET', ''):
          out.headers
            ..contentType = ContentType.html
            ..set(
              'Content-Security-Policy',
              "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; media-src 'self'; "
                  "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
            );
          out
            ..contentLength = _page.length
            ..add(_page);
          await out.close();
        case ('GET', 'list'):
          out.headers.contentType = ContentType.json;
          out.write(jsonEncode(await _list()));
          await out.close();
        case ('GET' || 'HEAD', 'file'):
          await _file(r);
        case ('POST', 'upload'):
          await _upload(r);
        default:
          await _end(out, HttpStatus.notFound);
      }
    } on Object {
      try {
        await out.close();
      } on Object {
        // The phone went away.
      }
    }
  }

  Future<void> _end(HttpResponse out, int status) {
    out
      ..statusCode = status
      ..contentLength = 0;
    return out.close();
  }

  Future<List<Map<String, Object>>> _list() async {
    final out = <Map<String, Object>>[];
    for (final folder in folders) {
      final root = _store.roots[folder];
      if (root == null || !fs.directory(root).existsSync()) continue;
      final files = <(String, FileStat)>[];
      await for (final f in fs.directory(root).list(recursive: true, followLinks: false).handleError((Object _) {})) {
        if (f is! File) continue;
        final path = _store.pathOf(f.path);
        if (path != null && isSafeSyncPath(path)) files.add((path, await f.stat()));
      }
      files.sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
      for (final (path, stat) in files.take(500)) {
        out.add({
          'path': path,
          'folder': folder.name,
          'name': path.substring(path.indexOf('/') + 1),
          'size': stat.size,
          'audio': _types[p.extension(path).toLowerCase()]?.primaryType == 'audio',
        });
      }
    }
    return out;
  }

  static final _types = {
    '.wav': ContentType('audio', 'wav'),
    '.mp3': ContentType('audio', 'mpeg'),
    '.flac': ContentType('audio', 'flac'),
    '.ogg': ContentType('audio', 'ogg'),
    '.m4a': ContentType('audio', 'mp4'),
    '.aac': ContentType('audio', 'aac'),
  };

  /// A file, or the part of it the player asks for (phones insist on that).
  Future<void> _file(HttpRequest r) async {
    final out = r.response;
    final path = r.uri.queryParameters['path'] ?? '';
    final place = folders.contains(SyncFolder.of(path)) ? _store.fileOf(path) : null;
    if (place == null || !await fs.file(place).exists()) return _end(out, HttpStatus.notFound);
    final file = fs.file(place);
    final size = await file.length();
    final type = _types[p.extension(place).toLowerCase()];
    final save = r.uri.queryParameters['save'] != null || type == null;
    out.headers
      ..contentType = type ?? ContentType.binary
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (save) {
      final name = Uri.encodeComponent(p.basename(place)).replaceAll("'", '%27');
      out.headers.set('Content-Disposition', "attachment; filename*=UTF-8''$name");
    }
    var from = 0;
    var to = size;
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(r.headers.value(HttpHeaders.rangeHeader) ?? '');
    if (m != null && (m[1]!.isNotEmpty || m[2]!.isNotEmpty)) {
      final first = int.tryParse(m[1]!);
      final last = int.tryParse(m[2]!);
      from = first ?? (size - last!).clamp(0, size);
      to = first == null || last == null ? size : (last + 1).clamp(0, size);
      if (from >= size || to <= from) {
        out.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        return _end(out, HttpStatus.requestedRangeNotSatisfiable);
      }
      out
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-${to - 1}/$size');
    }
    out.contentLength = to - from;
    if (r.method == 'GET') await out.addStream(file.openRead(from, to));
    await out.close();
  }

  /// Takes a file from the phone: songs of ours go to the projects,
  /// everything else to the shared files. Nothing is ever replaced.
  Future<void> _upload(HttpRequest r) async {
    final out = r.response;
    final given = (r.uri.queryParameters['name'] ?? '').split(RegExp(r'[\\/]')).last;
    var name = given.replaceAll(RegExp(r'[<>:"|?*\x00-\x1f]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
    if (name.length > 180) name = '${name.substring(0, 160)}${p.extension(name)}';
    final folder = p.extension(name).toLowerCase() == '.mm6' ? SyncFolder.projects : SyncFolder.shared;
    var path = '${folder.wire}/$name';
    if (!isSafeSyncPath(path) || r.contentLength < 0) return _end(out, HttpStatus.badRequest);
    if (r.contentLength > maxUpload) return _end(out, HttpStatus.requestEntityTooLarge);
    if (_store.has(path)) path = besidePath(path, '', _store.has);
    final target = _store.fileOf(path)!;
    final part = fs.file('$target.${randomToken(6)}.mm6part');
    try {
      await part.parent.create(recursive: true);
      final sink = part.openWrite();
      try {
        await sink.addStream(r);
      } finally {
        await sink.close();
      }
      if (await part.length() != r.contentLength) throw const FileSystemException('incomplete');
      // Somebody may have sent the same name meanwhile.
      if (await fs.file(target).exists()) throw const FileSystemException('taken');
      await part.rename(target);
    } on Object {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // Scans leave it out.
      }
      return _end(out, HttpStatus.internalServerError);
    }
    _onArrived?.call(path);
    await _end(out, HttpStatus.created);
  }

  // ---- The page ---------------------------------------------------------------

  static String _html(WebShareTexts t, WebShareColors dark, WebShareColors light) {
    const esc = HtmlEscape();
    String vars(WebShareColors c) => [for (final e in c.entries) '--${e.key}:${e.value}'].join(';');
    final rtl = t.language == 'fa';
    // No `</script>` can end the texts early.
    final words = jsonEncode(t.toJson()).replaceAll('<', r'\u003c');
    return '''
<!doctype html>
<html lang="${esc.convert(t.language)}" dir="${rtl ? 'rtl' : 'ltr'}">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex">
<title>${esc.convert(t.title)}</title>
<style>
:root{${vars(light)};color-scheme:light}
@media (prefers-color-scheme:dark){:root{${vars(dark)};color-scheme:dark}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 "IBM Plex Sans Condensed",Estedad,Tahoma,system-ui,sans-serif}
main{max-width:680px;margin:0 auto;padding:20px 16px 48px}
h1{font-size:20px;font-weight:500;margin:0 0 4px;display:flex;align-items:center;gap:12px}
h1::before{content:"";width:12px;height:12px;background:var(--accent)}
p{margin:0 0 20px;color:var(--dim)}
h2{font-size:12px;font-weight:600;letter-spacing:${rtl ? '0' : '.08em'};color:var(--dim);margin:28px 0 0;padding-bottom:8px;border-bottom:1px solid var(--line)}
h2 b{color:var(--accent-text);font-family:ui-monospace,monospace;margin-inline-end:8px}
.row{padding:12px 0;border-bottom:1px solid var(--line)}
.top{display:flex;gap:12px;align-items:center}
.name{flex:1;min-width:0;overflow-wrap:anywhere}
.size{font:12px ui-monospace,monospace;color:var(--dim);white-space:nowrap;direction:ltr}
audio{width:100%;height:40px;margin-top:8px}
a,.send{display:inline-flex;align-items:center;min-height:40px;padding:0 14px;border:1px solid var(--line);border-radius:3px;background:var(--surface);color:var(--text);text-decoration:none;font-size:14px;cursor:pointer}
.send{background:var(--accent);border-color:var(--accent);color:var(--on);font-weight:500;min-height:44px}
input[type=file]{position:absolute;opacity:0;width:1px;height:1px}
input:focus-visible+.send,a:focus-visible{outline:2px solid var(--text);outline-offset:2px}
#state{margin:10px 0 0;min-height:24px;color:var(--dim)}
</style>
<main>
<h1>${esc.convert(t.title)}</h1>
<p>${esc.convert(t.intro)}</p>
<input type="file" id="pick" multiple><label class="send" for="pick">${esc.convert(t.send)}</label>
<p id="state" role="status">${esc.convert(t.sendHint)}</p>
<div id="list"></div>
</main>
<script>
const T=$words,list=document.getElementById('list'),state=document.getElementById('state'),pick=document.getElementById('pick');
const size=n=>n>=1048576?(n/1048576).toFixed(1)+' MB':Math.max(1,Math.round(n/1024))+' KB';
const el=(tag,cls,text)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!=null)e.textContent=text;return e};
async function show(){
  const files=await (await fetch('list')).json();
  list.replaceChildren();
  let n=0;
  for(const [key,title] of [['exports',T.songs],['recordings',T.recordings],['projects',T.projects],['shared',T.files]]){
    const own=files.filter(f=>f.folder===key);
    if(!own.length)continue;
    const h=el('h2');h.append(el('b','',String(++n).padStart(2,'0')),title);list.append(h);
    for(const f of own){
      const url='file?path='+encodeURIComponent(f.path),row=el('div','row'),top=el('div','top'),save=el('a','',T.save);
      const name=el('div','name',f.name);name.dir='auto';
      save.href=url+'&save=1';save.setAttribute('aria-label',T.save+': '+f.name);
      top.append(name,el('div','size',size(f.size)),save);row.append(top);
      if(f.audio){const a=el('audio');a.controls=true;a.preload='none';a.src=url;a.setAttribute('aria-label',f.name);
        a.addEventListener('play',()=>document.querySelectorAll('audio').forEach(x=>x!==a&&x.pause()));row.append(a)}
      list.append(row);
    }
  }
  if(!n)list.append(el('p','',T.empty));
}
const send=f=>new Promise((ok,no)=>{const x=new XMLHttpRequest();x.open('POST','upload?name='+encodeURIComponent(f.name));
  x.upload.onprogress=e=>{state.textContent=T.sending+' '+f.name+' · '+Math.round(100*e.loaded/(e.total||1))+'%'};
  x.onload=()=>x.status===201?ok():no();x.onerror=no;x.send(f)});
pick.onchange=async()=>{
  let bad=0;
  for(const f of pick.files){try{await send(f)}catch(e){bad++}}
  state.textContent=bad?T.failed:T.sent;pick.value='';show();
};
show().catch(()=>{state.textContent=T.failed});
</script>
</html>
''';
  }
}
