-- Run this once in MySQL Workbench for Huddle's 1–5 star post ratings.
USE huddle;

CREATE TABLE IF NOT EXISTS post_ratings (
  post_id INT NOT NULL,
  user_id INT NOT NULL,
  rating TINYINT UNSIGNED NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (post_id, user_id),
  KEY idx_post_ratings_user (user_id),
  CONSTRAINT chk_post_rating_range CHECK (rating BETWEEN 1 AND 5),
  CONSTRAINT fk_post_ratings_post FOREIGN KEY (post_id)
    REFERENCES posts(post_id) ON DELETE CASCADE,
  CONSTRAINT fk_post_ratings_user FOREIGN KEY (user_id)
    REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
