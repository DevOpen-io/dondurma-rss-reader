# Teknik sağlamlaştırma (2026-12)

[Belge dizini](../README.md)

`feat/technical-hardening` branch'inde (taban `main` @ `36636e6`, sürüm `1.8.0+23`) yapılan denetim, düzeltme ve ölçümlerin kaydı. Branch GitHub'a push edildi (merge, tag, sürüm artışı ya da store gönderimi yapılmadı).

| Belge | İçerik |
|---|---|
| [PHASE3-REVISED-FINAL-REPORT.md](PHASE3-REVISED-FINAL-REPORT.md) | Phase 3 bağımsız inceleme eki: yazım sonucu, okuyucu görünürlüğü, kuyruk yakalama, disk güvenliği, bellek, gerçek kullanıcı performansı |
| [MAX-PERFORMANCE.md](MAX-PERFORMANCE.md) | Bu makinede ölçülmüş tabanlar ve Dondurma'nın onlara uzaklığı (tabanlar evrensel değildir) |
| [PHASE2-FINAL-REPORT.md](PHASE2-FINAL-REPORT.md) | **Güncel:** Phase 2 sonuçları, ölçümler, platform matrisi ve karar |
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
