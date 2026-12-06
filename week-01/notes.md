# Week 1: DDIA chapter 1, trade-offs in data systems architecture

Part covered: analytical vs operational systems, data warehouses and lakes, systems of record vs derived data.
Blog post: [OLTP, OLAP, and the source of truth](https://www.amratallah.space/blog/ddia-oltp-olap-source-of-truth)

## 1. Operational vs analytical systems

| | Operational (OLTP) | Analytical (OLAP) |
|---|---|---|
| Who uses it | Customers, through the app | Analysts, managers, the owner |
| Read pattern | A few rows, found by key | Scan many rows, aggregate them |
| Write pattern | Many small writes | Bulk imports or a stream of events |
| Data shows | The current state | History over time |
| Queries | Fixed, written by developers | Ad hoc |
| Main goal | Low latency per request | Fast scans over lots of data |

**The rule:** decide by the **access pattern**, not by who runs the query.
An admin changing one price is OLTP. A "top 10 best sellers" box that customers see is OLAP work.

## 2. Why keep them apart

1. Heavy reports would slow down the app for users.
2. Analytics needs data from many systems (shop, shipping, payments, marketing).
3. Different storage layouts: OLTP finds one row fast, OLAP scans one column fast (column storage reads only the needed columns and compresses well).
4. Access control: analysts read a lot but shouldn't write, or see personal data.

## 3. Warehouses, pipelines, lakes

- **Data warehouse:** a separate, read-only copy for analytics (Snowflake, BigQuery, Redshift, ClickHouse).
- **ETL:** extract → transform → load. **ELT:** load raw data first, transform inside the warehouse (keeps the raw data, so you can re-run transforms).
- **Data lake:** raw files in object storage (S3). **Lakehouse:** SQL on lake files using Parquet / Iceberg / Delta.
- **Reverse ETL:** send warehouse results back to operational tools.
- **Cost:** warehouse data is a bit behind, and every pipeline can break.

Scaling ladder for my shop: same database → read replica → summary tables → warehouse. Today: step 1 is enough.

## 4. System of record vs derived data

- **System of record (source of truth):** the official copy; written first; wins any disagreement.
- **Derived data:** built from other data (cache, search index, materialized view, warehouse, ML model). Can be rebuilt from the source.
- The same tool can play either role. It depends on how it's used.
- If they disagree: trust the source, rebuild the derived data.

## 5. Applied to my perfume shop

- `perfume_size_stock` (current quantity) is the **source of truth**.
- `perfume_stock_logs` is an **audit trail**; both are written in one transaction by one database function.
- In a full **inventory ledger**, the movements would be the source and the quantity would be derived.
- **Gap found:** a change made outside that function leaves no log row, and nothing checks for it. See [reconciliation.sql](reconciliation.sql).

## Key terms

| English | العربي |
|---|---|
| trade-off | مفاضلة بين حلين |
| access pattern | نمط الوصول للبيانات |
| current state | الحالة الحالية |
| aggregate | نتيجة تجميعية |
| ad hoc | غير مخطط لها مسبقًا |
| latency | زمن الاستجابة |
| data warehouse | مستودع البيانات |
| pipeline | خط نقل البيانات |
| data lake | بحيرة البيانات |
| read replica | نسخة للقراءة من قاعدة البيانات |
| system of record / source of truth | النظام المرجعي / مصدر الحقيقة |
| derived data | بيانات مشتقة |
| cache | ذاكرة مؤقتة |
| materialized view | نتيجة استعلام محفوظة |
| redundant | مكرر |
| transaction | معاملة |
| audit trail | سجل تدقيق |
| inventory ledger | دفتر حركات المخزون |
| reconciliation | مطابقة |
| drift apart | يبعدوا عن بعض |
