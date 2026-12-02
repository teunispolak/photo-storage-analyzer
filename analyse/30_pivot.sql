-- Pivot-ready flat file: one row per file on disk, written to photos_pivot.xlsx.
-- The catalog is a lookup here (capture date, last edit); catalog entries not
-- on disk are in reports/missing_from_disk.csv, not in the pivot.
--
-- Run after 20_join.sql, from inside the output folder.
-- Creates: view photos_located (photos with source and folder columns relative
--          to each file's scan root,
--          used by photos_pivot and reports/reconciliation.sql)
--          view photos_pivot (columns as in analyse/pivot_columns.csv)
-- Writes:  photos_pivot.xlsx, sheet "photos"
-- Needs DuckDB's excel extension; installed on first use.

INSTALL excel;
LOAD excel;

CREATE OR REPLACE VIEW photos_located AS
WITH p AS (
    -- paths relative to each file's own scan root
    SELECT ph.*,
        regexp_replace(ph.path, '/[^/]+$', '') AS folder_path,
        CASE WHEN ph.scan_root IS NOT NULL
              AND starts_with(lower(ph.path), lower(ph.scan_root) || '/')
             THEN substr(ph.path, length(ph.scan_root) + 2) END AS rel_path_any
    FROM photos ph
),
q AS (
    -- folder relative to the scan root: NULL outside it, '' for the root itself
    SELECT *,
        CASE WHEN rel_path_any IS NULL THEN NULL
             WHEN NOT contains(rel_path_any, '/') THEN ''
             ELSE regexp_replace(rel_path_any, '/[^/]+$', '') END AS rel_folder
    FROM p
)
SELECT q.*,
    CASE WHEN on_disk AND in_catalog THEN 'filesystem and catalog'
         WHEN on_disk THEN 'filesystem only' ELSE 'catalog only' END AS source
FROM q;

CREATE OR REPLACE VIEW photos_pivot AS
WITH q AS (SELECT * FROM photos_located WHERE on_disk)
SELECT
    q.type_group,
    q.ext,
    q.capture_year,
    q.date_source,
    CASE WHEN q.rel_folder = '' THEN '(root)'
         ELSE split_part(q.rel_folder, '/', 1) END AS top_folder,
    CASE WHEN q.rel_folder = '' THEN '(root)' ELSE q.rel_folder END AS folder,
    -- the folder directly below top_folder; empty directly in a top folder or the scan root
    nullif(split_part(q.rel_folder, '/', 2), '') AS subfolder,
    q.folder_path,
    q.name,
    round(q.size_bytes / 1e6, 1) AS size_mb,
    q.scan_root,
    year(q.last_modified) AS last_modified_year,
    year(q.touch_time) AS last_touched_year,
    year(q.last_edited) AS last_edited_year
FROM q;

COPY (SELECT * FROM photos_pivot ORDER BY folder_path, name)
TO 'photos_pivot.xlsx' (FORMAT xlsx, HEADER true, SHEET 'photos');
