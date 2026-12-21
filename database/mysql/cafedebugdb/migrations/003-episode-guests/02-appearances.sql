CREATE TABLE IF NOT EXISTS EpisodeGuest (
    EpisodeId INT UNSIGNED NOT NULL,
    GuestId INT NOT NULL,
    DisplayOrder INT NOT NULL,
    PRIMARY KEY (EpisodeId, GuestId),
    UNIQUE KEY IX_EpisodeGuest_EpisodeId_DisplayOrder (EpisodeId, DisplayOrder),
    INDEX IX_EpisodeGuest_GuestId_EpisodeId (GuestId, EpisodeId),
    CONSTRAINT FK_EpisodeGuest_Episode FOREIGN KEY (EpisodeId) REFERENCES Episode(Id) ON DELETE CASCADE,
    CONSTRAINT FK_EpisodeGuest_Guest FOREIGN KEY (GuestId) REFERENCES Guest(Id) ON DELETE RESTRICT
) ENGINE=InnoDB;
