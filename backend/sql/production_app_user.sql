-- Run in MySQL Workbench as a database administrator after the huddle
-- database exists. Replace the password placeholder before executing.
CREATE USER IF NOT EXISTS 'huddle_app'@'%' IDENTIFIED BY 'REPLACE_WITH_A_LONG_RANDOM_PASSWORD';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, REFERENCES
  ON huddle.* TO 'huddle_app'@'%';
FLUSH PRIVILEGES;

-- Then run these migrations against the huddle schema if they have not
-- already been applied:
USE huddle;
-- Open and execute huddle_rooms_collaboration.sql
-- Open and execute huddle_media_watch.sql
-- Open and execute huddle_post_rating.sql
