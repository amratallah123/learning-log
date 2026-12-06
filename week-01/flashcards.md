# Week 1 flashcards

Cover the answer, say it out loud (in English), then check.

1. **OLTP?**
   Online Transaction Processing. Few rows by key, current state, low latency. The app's backend.

2. **OLAP?**
   Online Analytical Processing. Scan many rows, read few columns, aggregate, look at history.

3. **How do you decide OLTP or OLAP?**
   By the access pattern, not by who runs the query.

4. **Why separate analytics from the main database?**
   Protect users from heavy queries, combine many sources, use column storage, control access.

5. **Why do analytical databases store data by column?**
   A query reads only the columns it needs, and similar values compress well.

6. **ETL vs ELT?**
   ETL transforms before loading. ELT loads raw data and transforms it inside the warehouse.

7. **Data lake?**
   Raw files in cheap object storage (like S3), processed later by whoever needs them.

8. **Reverse ETL?**
   Sending results from the warehouse back into operational tools.

9. **System of record?**
   The official copy of the data. Written first, wins any disagreement.

10. **Derived data?**
    Created from other data (cache, index, warehouse). Can always be rebuilt from the source.

11. **Source and copy disagree. What do you do?**
    Trust the source, then rebuild the derived data from it.

12. **In my shop, which stock table is the source of truth?**
    `perfume_size_stock` (the quantity). The log is an audit trail. In a full inventory ledger it would flip.
