-- Sample data. Included by init.sql.

INSERT INTO events (name, starts_at)
VALUES ('Demo Concert', now() + interval '30 days');

-- 10 rows x 10 seats = 100 seats: A-1 .. J-10
INSERT INTO seats (event_id, label)
SELECT 1, chr(64 + r) || '-' || s
FROM generate_series(1, 10) AS r, generate_series(1, 10) AS s;
