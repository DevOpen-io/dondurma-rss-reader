# Teknik sağlamlaştırma (2026-12)

[Belge dizini](../README.md)

`feat/technical-hardening` branch'inde (taban `main` @ `36636e6`, sürüm `1.8.0+23`) yapılan denetim, düzeltme ve ölçümlerin kaydı. Branch GitHub'a push edildi (merge, tag, sürüm artışı ya da store gönderimi yapılmadı).

| Belge | İçerik |
|---|---|
| [SQLITE-ACTIVATION-REPORT.md](SQLITE-ACTIVATION-REPORT.md) | **Güncel:** SQLite üretim aktivasyonu, göç/geri alma/kesinti/performans kanıtları, platform kararları, 1.9.0+24 paketleri |
| [SQLITE-ACTIVATION-TASK.md](SQLITE-ACTIVATION-TASK.md) | SQLite aktivasyonu görev özeti ve kontrol listesi |
| [FINAL-PLATFORM-MATRIX.md](FINAL-PLATFORM-MATRIX.md) | Platform hükümleri (SQLite aktivasyonu ve final stabilization) |
| [STABILIZATION-REPORT.md](STABILIZATION-REPORT.md) | D-6, web etiketi, Windows stale-lock ve CI test düzeltmeleri; tekrarlı çalıştırmalar; cihaz, Simulator ve CI kanıtları |
| [FINAL-STABILIZATION-TASK.md](FINAL-STABILIZATION-TASK.md) | Final stabilization görev özeti ve kontrol listesi |
| [FINAL-CROSS-PLATFORM-ACCEPTANCE.md](FINAL-CROSS-PLATFORM-ACCEPTANCE.md) | Android, Linux, Windows, macOS, iOS ve web çalışma zamanı kabulü, ölçümler ve kanıt yolları |
| [D4-D5-RESOLUTION-REPORT.md](D4-D5-RESOLUTION-REPORT.md) | D-4 (Türkçe I politikası), D-5 (Android BACK) ve D-3 (widget alıcısı) düzeltmeleri |
| [FINAL-MERGE-READINESS.md](FINAL-MERGE-READINESS.md) | main ← indexed incelemesi, merge stratejisi, SQLite etkinleştirme ve geri dönüş |
| [RELEASE-CHECKLIST.md](RELEASE-CHECKLIST.md) · [RELEASE-NOTES-DRAFT.md](RELEASE-NOTES-DRAFT.md) | Yayın kontrol listesi ve sürüm notu taslağı |
| [FINAL-ACCEPTANCE-TASK.md](FINAL-ACCEPTANCE-TASK.md) | Son kabul görev özeti ve kontrol listesi |
| [PHASE5-FINAL-REPORT.md](PHASE5-FINAL-REPORT.md) | Phase 5 kabul raporu, kararlar, CI, artifact'lar |
| [PHASE5-TASK.md](PHASE5-TASK.md) | Phase 5 görev metni (birebir) ve kontrol listesi |
| [STORAGE-ACTIVATION-POLICY.md](STORAGE-ACTIVATION-POLICY.md) | Yalnız bu dalda: yetkili arka uç, veritabanı durumları, geri dönüş, sıfırlama |
| [FINAL-MIGRATION-VERIFICATION.md](FINAL-MIGRATION-VERIFICATION.md) | Yalnız bu dalda: Phase 5 göç hataları, hata enjeksiyonu, bellek |
| [PERFORMANCE-ACCEPTANCE.md](PERFORMANCE-ACCEPTANCE.md) | Emülatör kare/bellek ölçümleri, en uzun karenin kaynağı |
| [LIFECYCLE-ACCEPTANCE.md](LIFECYCLE-ACCEPTANCE.md) | Phase 5 yaşam döngüsü maddeleri |
| [REAL-DEVICE-TEST-CHECKLIST.md](REAL-DEVICE-TEST-CHECKLIST.md) | Fiziksel cihaz kabul listesi ve kabul derlemeleri |
| [PHASE4-FINAL-REPORT.md](PHASE4-FINAL-REPORT.md) | Phase 4 sonuçları, kararlar, karşılaştırma tablosu, test ve CI durumu |
| [PHASE4-TASK.md](PHASE4-TASK.md) | Phase 4 görev metni (birebir) ve kontrol listesi |
| [FINAL-CORRECTNESS-MATRIX.md](FINAL-CORRECTNESS-MATRIX.md) | Her sorun için durum, commit, kanıt ve tekrar sonucu |
| [ADR-003-indexed-storage.md](ADR-003-indexed-storage.md) | Yalnız bu dalda: dizinli (SQLite) arşiv kararı, şema, dayanıklılık, gelecekte arama (FTS5) |
| [INDEXED-STORAGE-COMPARISON.md](INDEXED-STORAGE-COMPARISON.md) | Yalnız bu dalda: beş depolama adayı, eşdeğer işlemler, 100 → 100k |
| [STORAGE-MIGRATION-VERIFICATION.md](STORAGE-MIGRATION-VERIFICATION.md) | Yalnız bu dalda: göç protokolü, doğrulama, hata enjeksiyonu |
| [JOURNAL-INTEGRITY-REPORT.md](JOURNAL-INTEGRITY-REPORT.md) | Journal kurtarma kuralları, okur/yazar adilliği, bilinmeyen yazım sonuçları |
| [RESTORE-INTEGRITY-REPORT.md](RESTORE-INTEGRITY-REPORT.md) | Geri yükleme kurtarma durumları, bozuk kayıt, yalıtım |
| [REGEX-CORRECTNESS-REPORT.md](REGEX-CORRECTNESS-REPORT.md) | Regex karar kimliği, yerleşim, sınırlar, worker arızaları |
| [HIVE-GROWTH-ANALYSIS.md](HIVE-GROWTH-ANALYSIS.md) | Liste anlık görüntüsünün Hive büyümesi, 100 döngü |
| [USER-EXPERIENCE-PERFORMANCE.md](USER-EXPERIENCE-PERFORMANCE.md) | Emülatörde açılış, kaydırma, makale açma, bellek |
| [APPLE-PRIVACY-AUDIT.md](APPLE-PRIVACY-AUDIT.md) | iOS/macOS gizlilik bildirimi denetimi |
| [PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md) | Phase 3 bağımsız inceleme eki: yazım sonucu, okuyucu görünürlüğü, kuyruk yakalama, disk güvenliği, bellek, gerçek kullanıcı performansı |
| [MAX-PERFORMANCE.md](MAX-PERFORMANCE.md) | Bu makinede ölçülmüş tabanlar ve Dondurma'nın onlara uzaklığı (tabanlar evrensel değildir) |
| [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) | Phase 2 sonuçları, ölçümler, platform matrisi ve karar |
| [FINAL-REPORT.md](FINAL-REPORT.md) | Phase 1 özeti, sayılar, karar |
| [BASELINE.md](BASELINE.md) | Başlangıç ortamı ve kalite kapıları |
| [FINDINGS.md](FINDINGS.md) | Tüm bulgular (TH-xxx), durum, test, commit |
| [IMPLEMENTATION.md](IMPLEMENTATION.md) | Commit başına değişiklik, gerekçe, geri alma |
| [ARCHITECTURE-AUDIT.md](ARCHITECTURE-AUDIT.md) | Harita, doküman/kod çelişkileri, FeedProvider |
| [STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md) | Maliyet modeli, ölçümler, alternatifler |
| [ADR-001-storage-body-separation.md](ADR-001-storage-body-separation.md) | Gerçekçi gövdelerle storage ölçeklemesi, body separation prototipi, karar |
| [ADR-002-journaled-archive.md](ADR-002-journaled-archive.md) | Makale arşivi: snapshot + append log ve kernel kilidi; değişmezler, A/B ölçümü, tabana uzaklık |
| [SYNC-READINESS.md](SYNC-READINESS.md) | Yedek güvenilirliği, tam yedek fizibilitesi, sync |
| [SECURITY-AUDIT.md](SECURITY-AUDIT.md) | Güvenlik bulguları ve güvenli bulunanlar |
| [PLATFORM-MATRIX.md](PLATFORM-MATRIX.md) | Platform başına doğrulama, eksik özellik fizibilitesi |
| [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md) | Android lint kök nedeni, preflight, CI |
| [PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md) | Yöntem, gürültü analizi, önce/sonra |
| [TEST-REPORT.md](TEST-REPORT.md) | Test sayıları, kapsam, flaky kontrolü, atlananlar |
| [REMAINING-RISKS.md](REMAINING-RISKS.md) | Açık riskler, öncelikli öneriler, ölçülemeyenler |
| [benchmarks/](benchmarks/) | Ham benchmark JSON/CSV ([storage-scaling/](benchmarks/storage-scaling/): ADR-001 ham verisi, [journal/](benchmarks/journal/): ADR-002 A/B ham verisi, [phase3/](benchmarks/phase3/): Phase 3 ölçümleri) |
| [appendix/](appendix/) | Alt denetimlerin ham (İngilizce) notları |

Benchmark'ları yeniden koşmak için: `tool/benchmarks/run.sh <çıktı.json>` (host VM, JIT; cihaz performansı değildir). Storage ölçekleme: `tool/benchmarks/run_storage_scaling.sh <dizin> [boyutlar] [varyantlar]`.
