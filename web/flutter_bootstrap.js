{{flutter_js}}
{{flutter_build_config}}

(function () {
  var boot = window.__exmindBoot || {
    update: function () {},
    dismiss: function () {},
    isDismissed: function () { return true; }
  };

  boot.update(3, '正在清理缓存并准备核心资源...', '即将并行下载程序、图形引擎与字体', 0);

  // =========================================================================
  // 统一全局字节池并行流式下载引擎：
  // 1) 在首刻即并行流式预拉取全部 4 个核心大文件（main.dart.js + canvaskit.wasm + 2 个 MiSans 子集字体），
  //    消除三段串行瀑布等待；
  // 2) 将全部核心下载字节统一汇总映射到整体进度条的 4% -> 88%（绝不把核心下载困在单一阶段停滞）；
  // 3) Flutter 请求 CanvasKit / 字体时直接命中内存中的同源流式缓存（零重复下载）；
  // 4) 首帧绘制完成后自动还原原生 window.fetch 并释放全部临时 ArrayBuffer。
  // =========================================================================
  var nativeFetch = window.fetch.bind(window);
  var bootFetchActive = true;
  var inflightByPath = {};
  var blobUrlsToRevoke = [];

  var isChromiumCk =
    typeof Intl !== 'undefined' &&
    typeof Intl.v8BreakIterator !== 'undefined' &&
    typeof Intl.Segmenter !== 'undefined' &&
    typeof ImageDecoder !== 'undefined';

  var ckWasmRel = isChromiumCk ? 'canvaskit/chromium/canvaskit.wasm' : 'canvaskit/canvaskit.wasm';
  var ckWasmFallback = isChromiumCk ? 5463539 : 7315452;

  var CORE_POOL = {
    main:  { path: 'main.dart.js',                                 loaded: 0, total: 4063821, done: false, label: '程序' },
    wasm:  { path: ckWasmRel,                                      loaded: 0, total: ckWasmFallback, done: false, label: '引擎' },
    fontR: { path: 'assets/assets/fonts/MiSans-Regular.subset.ttf', loaded: 0, total: 1655516, done: false, label: '字体' },
    fontS: { path: 'assets/assets/fonts/MiSans-Semibold.subset.ttf',loaded: 0, total: 1637848, done: false, label: '字体' }
  };
  var CORE_KEYS = ['main', 'wasm', 'fontR', 'fontS'];

  var engineInitializing = false;
  var appMounting = false;

  function normalizePath(url) {
    try {
      var u = new URL(url, document.baseURI);
      var p = u.pathname.replace(/^\/+/, '');
      return p;
    } catch (_) {
      return String(url || '').replace(/^\/+/, '').split('?')[0];
    }
  }

  function formatSize(bytes) {
    if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(2) + ' MB';
    return Math.max(1, Math.round(bytes / 1024)) + ' KB';
  }

  function refreshGlobalProgress() {
    if (!bootFetchActive || boot.isDismissed()) return;

    var loaded = 0;
    var total = 0;
    var pendingLabels = [];
    var seenLabel = {};

    for (var i = 0; i < CORE_KEYS.length; i++) {
      var item = CORE_POOL[CORE_KEYS[i]];
      loaded += item.loaded;
      total += item.total;
      if (!item.done && !seenLabel[item.label]) {
        seenLabel[item.label] = true;
        pendingLabels.push(item.label);
      }
    }

    var downloadRatio = total > 0 ? Math.min(1, loaded / total) : 0;
    // 核心字节池直接线性映射到全局进度的 4% -> 88%（共 84% 跨度，绝不卡死停滞）
    var pct = 4 + downloadRatio * 84;
    if (appMounting) {
      pct = Math.max(pct, 94);
    } else if (engineInitializing && downloadRatio >= 0.99) {
      pct = Math.max(pct, 90);
    }

    var stageIdx = 1;
    var stepText = '正在并行下载核心资源...';
    var detailText = '已下载 ' + formatSize(loaded) + ' / ' + formatSize(total);

    if (appMounting) {
      stageIdx = 3;
      stepText = '正在挂载工作台并绘制首帧画布...';
      detailText = '即将进入 ExMind 导图空间';
    } else if (downloadRatio >= 0.995) {
      stageIdx = 2;
      stepText = '正在初始化 CanvasKit 图形引擎...';
      detailText = '核心资源就绪（' + formatSize(loaded) + '）· 正在编译内核';
    } else if (pendingLabels.length > 0) {
      stageIdx = pendingLabels.indexOf('程序') === -1 && pendingLabels.indexOf('引擎') === -1 ? 2 : 1;
      stepText = '正在下载核心资源（' + pendingLabels.join(' · ') + '）';
      detailText = '已下载 ' + formatSize(loaded) + ' / ' + formatSize(total);
    }

    boot.update(pct, stepText, detailText, stageIdx);
  }

  function streamFetchToBuffer(relPath, poolItem, fetchInit) {
    var norm = normalizePath(relPath);
    if (inflightByPath[norm]) return inflightByPath[norm];

    var promise = nativeFetch(relPath, fetchInit).then(function (response) {
      if (!response || !response.ok) {
        if (poolItem) poolItem.done = true;
        refreshGlobalProgress();
        return {
          ok: false,
          status: response ? response.status : 500,
          statusText: response ? response.statusText : 'Error',
          headers: response ? response.headers : undefined,
          buffer: new ArrayBuffer(0)
        };
      }

      var encoded = !!response.headers.get('content-encoding');
      var cl = parseInt(response.headers.get('content-length') || '0', 10);
      if (poolItem && !encoded && cl > 0) {
        poolItem.total = cl;
      }

      if (!response.body || typeof ReadableStream === 'undefined') {
        return response.arrayBuffer().then(function (buf) {
          if (poolItem) {
            poolItem.loaded = buf.byteLength;
            poolItem.total = Math.max(poolItem.total, buf.byteLength);
            poolItem.done = true;
          }
          refreshGlobalProgress();
          return {
            ok: true,
            status: response.status,
            statusText: response.statusText,
            headers: response.headers,
            buffer: buf
          };
        });
      }

      var reader = response.body.getReader();
      var chunks = [];
      var totalLen = 0;

      function pump() {
        return reader.read().then(function (result) {
          if (result.done) {
            var merged = new Uint8Array(totalLen);
            var offset = 0;
            for (var i = 0; i < chunks.length; i++) {
              merged.set(chunks[i], offset);
              offset += chunks[i].byteLength;
            }
            if (poolItem) {
              poolItem.loaded = totalLen;
              poolItem.total = totalLen > 0 ? totalLen : poolItem.total;
              poolItem.done = true;
            }
            refreshGlobalProgress();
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
          if (poolItem) {
            poolItem.loaded = totalLen;
            if (totalLen > poolItem.total) poolItem.total = totalLen;
          }
          refreshGlobalProgress();
          return pump();
        });
      }

      return pump();
    }).catch(function () {
      if (poolItem) poolItem.done = true;
      refreshGlobalProgress();
      return null;
    });

    inflightByPath[norm] = promise;
    return promise;
  }

  function makeResponseFromCache(cached) {
    var headers = new Headers(cached.headers || undefined);
    // cached.buffer 已是解压后的明文载荷，移除预压缩响应自带的编码与压缩长度头，避免任何浏览器校验错配。
    headers.delete('content-encoding');
    headers.delete('content-length');
    return new Response(cached.buffer, {
      status: cached.status,
      statusText: cached.statusText,
      headers: headers
    });
  }

  window.__exmindRestoreFetch = function () {
    if (!bootFetchActive) return;
    bootFetchActive = false;
    window.fetch = nativeFetch;
    inflightByPath = {};
    for (var i = 0; i < blobUrlsToRevoke.length; i++) {
      try { URL.revokeObjectURL(blobUrlsToRevoke[i]); } catch (_) {}
    }
    blobUrlsToRevoke = [];
  };

  window.fetch = function (input, init) {
    if (!bootFetchActive) return nativeFetch(input, init);
    var url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
    var isGet = !init || !init.method || init.method.toUpperCase() === 'GET';
    if (!isGet) return nativeFetch(input, init);

    var norm = normalizePath(url);

    // 1) 强制刷新 Manifest 与随版本树摇变动的图标字体，自愈老客户端历史 immutable 磁盘缓存
    if (/(^|\/)assets\/(FontManifest\.json|AssetManifest\.[^/?#]+|fonts\/MaterialIcons-Regular\.otf|packages\/aether_ui\/assets\/fonts\/MaterialSymbolsRounded[^/?#]*\.ttf)$/i.test(norm)) {
      var manifestInit = Object.assign({}, init || {}, { cache: 'reload' });
      return nativeFetch(input, manifestInit);
    }

    // 2) 命中已并行预流的 CanvasKit WASM 或 MiSans 子集字体缓存（零二次网络请求）
    if (inflightByPath[norm]) {
      return inflightByPath[norm].then(function (cached) {
        if (cached && cached.ok) return makeResponseFromCache(cached);
        return nativeFetch(input, init);
      });
    }

    // 3) 兜底：若某浏览器走的是另一份 canvaskit.wasm 变体，依然实时接入全局字节池
    if (/canvaskit\.wasm$/i.test(norm)) {
      CORE_POOL.wasm.path = norm;
      return streamFetchToBuffer(url, CORE_POOL.wasm, init).then(function (cached) {
        if (cached && cached.ok) return makeResponseFromCache(cached);
        return nativeFetch(input, init);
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

  var bootFailed = false;

  function onBootFailure(err) {
    if (bootFailed || boot.isDismissed()) return;
    bootFailed = true;
    if (typeof window.__exmindRestoreFetch === 'function') {
      window.__exmindRestoreFetch();
    }
    if (window.console && typeof console.error === 'function') {
      console.error('[ExMind Boot] 启动失败：', err);
    }

    var loaderEl = document.getElementById('exmind-boot-loader');
    var stepEl = document.getElementById('exmind-boot-step');
    var pctEl = document.getElementById('exmind-boot-pct');
    var detailEl = document.getElementById('exmind-boot-detail');

    if (loaderEl) {
      loaderEl.setAttribute('role', 'alert');
      loaderEl.style.pointerEvents = 'auto';
    }
    if (pctEl) {
      pctEl.style.display = 'none';
    }
    if (stepEl) {
      stepEl.textContent = '应用启动失败，请重试';
      stepEl.style.whiteSpace = 'normal';
    }
    if (detailEl) {
      var errMsg = '';
      if (err && typeof err.message === 'string' && err.message.trim()) {
        errMsg = err.message.trim();
      } else if (typeof err === 'string' && err.trim()) {
        errMsg = err.trim();
      }
      detailEl.style.whiteSpace = 'normal';
      detailEl.textContent = errMsg
        ? '资源加载或图形引擎初始化异常（' + errMsg + '）'
        : '未能完成资源下载或 WebGL/CanvasKit 初始化，请检查网络或浏览器设置后重试。';
    }

    if (!document.getElementById('exmind-boot-reload-btn')) {
      var host = (detailEl && detailEl.parentNode) || loaderEl || document.body;
      if (host) {
        var btn = document.createElement('button');
        btn.id = 'exmind-boot-reload-btn';
        btn.type = 'button';
        btn.textContent = '重新加载';
        btn.style.marginTop = '14px';
        btn.style.padding = '8px 18px';
        btn.style.borderRadius = '8px';
        btn.style.border = '1px solid var(--tide-muted, #8E97A8)';
        btn.style.background = 'var(--tide-fg, #14171F)';
        btn.style.color = 'var(--tide-surface, #FFFFFF)';
        btn.style.fontSize = '13px';
        btn.style.fontWeight = '600';
        btn.style.cursor = 'pointer';
        btn.addEventListener('click', function () {
          window.location.reload();
        });
        host.appendChild(btn);
      }
    }
  }

  cleanupLegacyServiceWorkers().finally(function () {
    boot.update(4, '正在并行下载核心资源（程序 · 引擎 · 字体）', '连接高速通道中...', 1);

    // 立即并行启动全部 4 个核心文件的流式拉取（HTTP/2 多路复用，实时驱动同一条全局 Tide 进度条）
    var mainPromise = streamFetchToBuffer(CORE_POOL.main.path, CORE_POOL.main);
    streamFetchToBuffer(CORE_POOL.wasm.path, CORE_POOL.wasm);
    streamFetchToBuffer(CORE_POOL.fontR.path, CORE_POOL.fontR);
    streamFetchToBuffer(CORE_POOL.fontS.path, CORE_POOL.fontS);

    mainPromise.then(function (cachedMain) {
      // main.dart.js 一旦完成流式下载，立即通过 Blob URL 执行（零二次下载），
      // 其余尚未下完的引擎/字体字节继续在后台并行推进进度条
      if (cachedMain && cachedMain.ok && cachedMain.buffer && cachedMain.buffer.byteLength > 0) {
        try {
          var jsBlob = new Blob([cachedMain.buffer], { type: 'application/javascript' });
          var blobUrl = URL.createObjectURL(jsBlob);
          blobUrlsToRevoke.push(blobUrl);
          if (window._flutter && _flutter.buildConfig && Array.isArray(_flutter.buildConfig.builds)) {
            for (var b = 0; b < _flutter.buildConfig.builds.length; b++) {
              if (_flutter.buildConfig.builds[b].compileTarget === 'dart2js') {
                _flutter.buildConfig.builds[b].mainJsPath = blobUrl;
              }
            }
          }
        } catch (_) {}
      }

      var loadPromise = _flutter.loader.load({
        config: {
          // 同源 /canvaskit/ 托管并享受 30 天 immutable 强缓存，零跨境访问 gstatic.com
          canvasKitBaseUrl: 'canvaskit/'
        },
        onEntrypointLoaded: async function (engineInitializer) {
          try {
            engineInitializing = true;
            refreshGlobalProgress();
            var appRunner = await engineInitializer.initializeEngine({
              canvasKitBaseUrl: 'canvaskit/'
            });
            appMounting = true;
            refreshGlobalProgress();
            await appRunner.runApp();
            boot.update(96, '正在绘制首帧画布...', '即将进入 ExMind 工作台', 3);
            // 兜底：若 4 秒内未收到 Dart 首帧事件仍自动淡出，绝不阻塞交互
            setTimeout(function () {
              boot.dismiss();
            }, 4000);
          } catch (err) {
            onBootFailure(err);
          }
        }
      });
      if (loadPromise && typeof loadPromise.catch === 'function') {
        loadPromise.catch(onBootFailure);
      }
    }).catch(onBootFailure);
  });
})();
