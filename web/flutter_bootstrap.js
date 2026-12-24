{{flutter_js}}
{{flutter_build_config}}

(function () {
  var boot = window.__exmindBoot || {
    update: function () {},
    dismiss: function () {},
    isDismissed: function () { return true; }
  };

  boot.update(12, '正在下载应用脚本与图形引擎...', '并行拉取核心程序与本地 CanvasKit', 1);

  // 启动期轻量 fetch 观测器：
  // 1) 对同一份子集字体 URL 做并发去重（避免 FontManifest 多别名触发重复下载）；
  // 2) 实时统计 canvaskit.wasm 与中文字体的流式下载字节并更新真实进度条；
  // 3) 首帧渲染完成后自动还原原生 window.fetch。
  var nativeFetch = window.fetch.bind(window);
  var tracked = {};
  var inflightFontFetches = {};
  var engineDone = false;
  var bootFetchActive = true;

  window.__exmindRestoreFetch = function () {
    if (!bootFetchActive) return;
    bootFetchActive = false;
    window.fetch = nativeFetch;
    inflightFontFetches = {};
  };

  function formatSize(bytes) {
    if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(2) + ' MB';
    return Math.max(1, Math.round(bytes / 1024)) + ' KB';
  }

  function refreshDownloadProgress() {
    if (!bootFetchActive || boot.isDismissed()) return;
    var loaded = 0;
    var total = 0;
    var hasFont = false;
    var keys = Object.keys(tracked);
    for (var i = 0; i < keys.length; i++) {
      var item = tracked[keys[i]];
      loaded += item.loaded;
      total += item.total;
      if (item.kind === 'font') hasFont = true;
    }
    if (loaded <= 0) return;

    var ratio = total > 0 ? Math.min(1, loaded / total) : Math.min(0.92, loaded / (5.2 * 1024 * 1024));
    if (hasFont && engineDone) {
      var pctFont = 68 + Math.round(ratio * 18);
      boot.update(
        pctFont,
        '正在加载 MiSans 精简中文字体...',
        '已下载 ' + formatSize(loaded) + (total > 0 ? ' / ' + formatSize(total) : ''),
        2
      );
    } else {
      var pctEngine = 16 + Math.round(ratio * 44);
      boot.update(
        pctEngine,
        hasFont ? '正在下载引擎与中文字体...' : '正在下载 CanvasKit 图形引擎...',
        '已下载 ' + formatSize(loaded) + (total > 0 ? ' / ' + formatSize(total) : ''),
        hasFont ? 2 : 1
      );
    }
  }

  function wrapStreamProgress(response, key, kind, fallbackBytes) {
    if (!response || !response.ok || !response.body || typeof ReadableStream === 'undefined') {
      return response;
    }
    var cl = parseInt(response.headers.get('content-length') || '0', 10);
    var entry = tracked[key] || { loaded: 0, total: cl > 0 ? cl : fallbackBytes, kind: kind };
    if (cl > 0) entry.total = cl;
    tracked[key] = entry;

    var reader = response.body.getReader();
    var stream = new ReadableStream({
      start: function (controller) {
        function pump() {
          reader.read().then(function (result) {
            if (result.done) {
              if (entry.loaded > entry.total) entry.total = entry.loaded;
              refreshDownloadProgress();
              controller.close();
              return;
            }
            entry.loaded += result.value.byteLength;
            if (entry.loaded > entry.total) entry.total = entry.loaded;
            refreshDownloadProgress();
            controller.enqueue(result.value);
            pump();
          }).catch(function (err) {
            controller.error(err);
          });
        }
        pump();
      },
      cancel: function (reason) {
        return reader.cancel(reason);
      }
    });

    return new Response(stream, {
      status: response.status,
      statusText: response.statusText,
      headers: response.headers
    });
  }

  function readStreamToArrayBuffer(response, key, kind, fallbackBytes) {
    if (!response || !response.ok) {
      return Promise.resolve({
        ok: false,
        status: response ? response.status : 500,
        statusText: response ? response.statusText : 'Error',
        headers: response ? response.headers : undefined,
        buffer: new ArrayBuffer(0)
      });
    }
    if (!response.body || typeof ReadableStream === 'undefined') {
      return response.arrayBuffer().then(function (buf) {
        return {
          ok: true,
          status: response.status,
          statusText: response.statusText,
          headers: response.headers,
          buffer: buf
        };
      });
    }
    var cl = parseInt(response.headers.get('content-length') || '0', 10);
    var entry = tracked[key] || { loaded: 0, total: cl > 0 ? cl : fallbackBytes, kind: kind };
    if (cl > 0) entry.total = cl;
    tracked[key] = entry;

    var reader = response.body.getReader();
    var chunks = [];
    var totalLen = 0;

    function pump() {
      return reader.read().then(function (result) {
        if (result.done) {
          if (entry.loaded > entry.total) entry.total = entry.loaded;
          refreshDownloadProgress();
          var merged = new Uint8Array(totalLen);
          var offset = 0;
          for (var i = 0; i < chunks.length; i++) {
            merged.set(chunks[i], offset);
            offset += chunks[i].byteLength;
          }
          return {
            ok: true,
            status: response.status,
            statusText: response.statusText,
            headers: response.headers,
            buffer: merged.buffer
          };
        }
        chunks.push(result.value);
        totalLen += result.value.byteLength;
        entry.loaded += result.value.byteLength;
        if (entry.loaded > entry.total) entry.total = entry.loaded;
        refreshDownloadProgress();
        return pump();
      });
    }

    return pump();
  }

  window.fetch = function (input, init) {
    if (!bootFetchActive) return nativeFetch(input, init);
    var url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
    var isGet = !init || !init.method || init.method.toUpperCase() === 'GET';
    var isManifest = /(^|\/)assets\/(FontManifest\.json|AssetManifest\.[^/?#]+)(\?|$)/i.test(url);
    var isFont = /\.subset\.ttf(\?|$)/i.test(url) || /MiSans.*\.ttf(\?|$)/i.test(url);
    var isWasm = /canvaskit\.wasm(\?|$)/i.test(url);

    // 强制绕过旧版浏览器可能残留的 immutable 磁盘缓存，并用服务端最新的 no-cache 响应刷新缓存
    if (isManifest && isGet) {
      var manifestInit = Object.assign({}, init || {}, { cache: 'reload' });
      return nativeFetch(input, manifestInit);
    }

    if (isFont && isGet) {
      if (!inflightFontFetches[url]) {
        inflightFontFetches[url] = nativeFetch(input, init).then(function (res) {
          return readStreamToArrayBuffer(res, url, 'font', 1650 * 1024);
        });
      }
      return inflightFontFetches[url].then(function (cached) {
        return new Response(cached.buffer, {
          status: cached.status,
          statusText: cached.statusText,
          headers: cached.headers
        });
      });
    }

    if (isWasm) {
      return nativeFetch(input, init).then(function (res) {
        return wrapStreamProgress(res, url, 'wasm', 5400 * 1024);
      });
    }

    return nativeFetch(input, init);
  };

  function cleanupLegacyServiceWorkers() {
    if (!('serviceWorker' in navigator)) return Promise.resolve();
    return navigator.serviceWorker.getRegistrations().then(function (regs) {
      var legacy = regs.filter(function (r) {
        var scriptUrl = (r.active && r.active.scriptURL) ||
          (r.waiting && r.waiting.scriptURL) ||
          (r.installing && r.installing.scriptURL) || '';
        return scriptUrl.indexOf('flutter_service_worker.js') !== -1;
      });
      if (!legacy.length) return;
      var tasks = legacy.map(function (r) {
        return r.unregister().catch(function () {});
      });
      if ('caches' in window && window.caches && typeof window.caches.keys === 'function') {
        tasks.push(
          window.caches.keys().then(function (keys) {
            return Promise.all(keys.map(function (k) {
              if (k.indexOf('flutter-') === 0) {
                return window.caches.delete(k).catch(function () {});
              }
              return Promise.resolve();
            }));
          }).catch(function () {})
        );
      }
      return Promise.all(tasks);
    }).catch(function () {});
  }

  cleanupLegacyServiceWorkers().finally(function () {
    _flutter.loader.load({
      config: {
        // 直接从自有同源 /canvaskit/ 加载并享受 30 天 immutable 强缓存，避免跨境访问 gstatic.com
        canvasKitBaseUrl: 'canvaskit/'
      },
      onEntrypointLoaded: async function (engineInitializer) {
        boot.update(64, '正在初始化 CanvasKit 图形引擎...', '编译 WebAssembly 并载入字体清单', 2);
        var appRunner = await engineInitializer.initializeEngine({
          canvasKitBaseUrl: 'canvaskit/'
        });
        engineDone = true;
        boot.update(86, '正在挂载工作台与恢复项目...', '准备渲染导图画布', 3);
        await appRunner.runApp();
        boot.update(95, '正在绘制首帧画布...', '即将进入工作台', 3);
        // 兜底：若 4 秒内未收到 Dart 首帧事件仍自动淡出，绝不阻塞交互
        setTimeout(function () {
          boot.dismiss();
        }, 4000);
      }
    });
  });
})();
