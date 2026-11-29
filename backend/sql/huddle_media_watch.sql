-- Run this in MySQL Workbench against the existing Huddle database.
USE huddle;

-- Uploaded media files are stored on the backend disk for the project demo.
-- The Flutter app receives a protected API URL; storage_path is never exposed.
CREATE TABLE IF NOT EXISTS media_uploads (
  media_id INT NOT NULL AUTO_INCREMENT,
  room_id INT NOT NULL,
  uploader_id INT NOT NULL,
  media_type ENUM('image', 'video') NOT NULL,
  source_type ENUM('upload', 'url') NOT NULL DEFAULT 'upload',
  media_url VARCHAR(1000) NOT NULL,
  storage_path VARCHAR(500) NULL,
  mime_type VARCHAR(100) NOT NULL,
  original_name VARCHAR(255) NOT NULL,
  title VARCHAR(255) NOT NULL,
  file_size BIGINT UNSIGNED NOT NULL DEFAULT 0,
  thumbnail_url VARCHAR(1000) NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (media_id),
  KEY idx_media_room_created (room_id, created_at),
  KEY idx_media_uploader (uploader_id),
  CONSTRAINT fk_media_room
    FOREIGN KEY (room_id) REFERENCES rooms(room_id) ON DELETE CASCADE,
  CONSTRAINT fk_media_uploader
    FOREIGN KEY (uploader_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- The room has one active watch session at a time. Old sessions remain as history.
CREATE TABLE IF NOT EXISTS watch_sessions (
  session_id INT NOT NULL AUTO_INCREMENT,
  room_id INT NOT NULL,
  media_id INT NOT NULL,
  started_by INT NOT NULL,
  current_position_ms BIGINT UNSIGNED NOT NULL DEFAULT 0,
  playback_status ENUM('playing', 'paused') NOT NULL DEFAULT 'paused',
  session_status ENUM('active', 'ended') NOT NULL DEFAULT 'active',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (session_id),
  KEY idx_watch_room_status (room_id, session_status, updated_at),
  KEY idx_watch_media (media_id),
  CONSTRAINT fk_watch_room
    FOREIGN KEY (room_id) REFERENCES rooms(room_id) ON DELETE CASCADE,
  CONSTRAINT fk_watch_media
    FOREIGN KEY (media_id) REFERENCES media_uploads(media_id) ON DELETE CASCADE,
  CONSTRAINT fk_watch_started_by
    FOREIGN KEY (started_by) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS watch_reactions (
  reaction_id INT NOT NULL AUTO_INCREMENT,
  session_id INT NOT NULL,
  user_id INT NOT NULL,
  reaction_type ENUM('like', 'love', 'laugh', 'wow', 'angry') NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (reaction_id),
  KEY idx_watch_reactions_session (session_id, created_at),
  KEY idx_watch_reactions_user (user_id),
  CONSTRAINT fk_watch_reaction_session
    FOREIGN KEY (session_id) REFERENCES watch_sessions(session_id) ON DELETE CASCADE,
  CONSTRAINT fk_watch_reaction_user
    FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Existing gallery tables may only allow image/video. Keep those rows while
-- enabling shared documents and audio attachments too.
ALTER TABLE media_uploads
  MODIFY COLUMN media_type ENUM('image', 'video', 'file') NOT NULL;

-- Feed photo/video attachments use the same private backend disk storage.
CREATE TABLE IF NOT EXISTS post_media (
  post_id INT NOT NULL,
  uploader_id INT NOT NULL,
  media_type ENUM('image', 'video') NOT NULL,
  storage_path VARCHAR(500) NOT NULL,
  mime_type VARCHAR(100) NOT NULL,
  original_name VARCHAR(255) NOT NULL,
  file_size BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (post_id),
  KEY idx_post_media_uploader (uploader_id),
  CONSTRAINT fk_post_media_post
    FOREIGN KEY (post_id) REFERENCES posts(post_id) ON DELETE CASCADE,
  CONSTRAINT fk_post_media_uploader
    FOREIGN KEY (uploader_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
