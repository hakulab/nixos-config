-- =================================================================================================
-- Auto-label Wakapi projects by repository path
-- =================================================================================================

WITH candidates AS (
  SELECT
    h.user_id,
    h.project,
    CASE
      WHEN bool_or(h.entity ~* '/gitlab/') THEN 'work-jq'
      WHEN bool_or(h.entity ~* '/github/') THEN 'personal'
    END AS label
  FROM heartbeats h
  WHERE h.time >= now() - interval '7 days'
    AND h.project <> ''
    AND NOT EXISTS (
      SELECT 1
      FROM project_labels pl
      WHERE pl.user_id = h.user_id
        AND pl.project_key = h.project
    )
  GROUP BY h.user_id, h.project
)
INSERT INTO project_labels (user_id, project_key, label)
SELECT user_id, project, label
FROM candidates
WHERE label IS NOT NULL;
