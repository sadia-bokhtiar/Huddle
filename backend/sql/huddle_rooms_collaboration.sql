-- Run this once in MySQL Workbench to add room calling, shared maps and events.
USE huddle;

CREATE TABLE IF NOT EXISTS call_sessions (
  call_id INT NOT NULL AUTO_INCREMENT,
  room_id INT NOT NULL,
  started_by INT NOT NULL,
  call_status ENUM('ringing', 'active', 'completed', 'missed', 'cancelled')
    NOT NULL DEFAULT 'ringing',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  answered_at DATETIME NULL,
  ended_at DATETIME NULL,
  duration_seconds INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (call_id),
  KEY idx_call_room_created (room_id, created_at),
  KEY idx_call_started_by (started_by),
  CONSTRAINT fk_call_room FOREIGN KEY (room_id)
    REFERENCES rooms(room_id) ON DELETE CASCADE,
  CONSTRAINT fk_call_started_by FOREIGN KEY (started_by)
    REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS call_participants (
  call_participant_id INT NOT NULL AUTO_INCREMENT,
  call_id INT NOT NULL,
  user_id INT NOT NULL,
  call_status ENUM('invited', 'accepted', 'declined', 'missed', 'left')
    NOT NULL DEFAULT 'invited',
  invited_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  accepted_at DATETIME NULL,
  joined_at DATETIME NULL,
  left_at DATETIME NULL,
  PRIMARY KEY (call_participant_id),
  UNIQUE KEY uq_call_participant (call_id, user_id),
  KEY idx_call_participant_user (user_id, invited_at),
  CONSTRAINT fk_call_participant_call FOREIGN KEY (call_id)
    REFERENCES call_sessions(call_id) ON DELETE CASCADE,
  CONSTRAINT fk_call_participant_user FOREIGN KEY (user_id)
    REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS room_events (
  event_id INT NOT NULL AUTO_INCREMENT,
  room_id INT NOT NULL,
  created_by INT NOT NULL,
  title VARCHAR(120) NOT NULL,
  description VARCHAR(500) NULL,
  starts_at DATETIME NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (event_id),
  KEY idx_room_event_starts (room_id, starts_at),
  CONSTRAINT fk_room_event_room FOREIGN KEY (room_id)
    REFERENCES rooms(room_id) ON DELETE CASCADE,
  CONSTRAINT fk_room_event_creator FOREIGN KEY (created_by)
    REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS room_exploration_sessions (
  exploration_id INT NOT NULL AUTO_INCREMENT,
  room_id INT NOT NULL,
  started_by INT NOT NULL,
  place_name VARCHAR(120) NOT NULL DEFAULT 'World tour',
  latitude DECIMAL(10,7) NOT NULL DEFAULT 23.8103,
  longitude DECIMAL(10,7) NOT NULL DEFAULT 90.4125,
  zoom DECIMAL(5,2) NOT NULL DEFAULT 4.00,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (exploration_id),
  KEY idx_exploration_room_active (room_id, is_active, updated_at),
  CONSTRAINT fk_exploration_room FOREIGN KEY (room_id)
    REFERENCES rooms(room_id) ON DELETE CASCADE,
  CONSTRAINT fk_exploration_started_by FOREIGN KEY (started_by)
    REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
