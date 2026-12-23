-- Script de episodes e detalhes do episódio (executar em produção).

-- Este script adiciona as colunas novas e cria as tabelas permanentes.
-- Ainda não preenche dados nem torna Slug obrigatório.

-- ============================================================
-- Café Debug - Atualização inicial do schema de produção
-- Executar após backup validado do banco
-- ============================================================

-- 1. Adiciona os campos da nova feature em Episode.
ALTER TABLE Episode
    ADD COLUMN Slug VARCHAR(150) NULL,
    ADD COLUMN DurationSeconds INT NULL,
    ADD COLUMN `Version` BIGINT NOT NULL DEFAULT 1;

-- 2. Cria a tabela permanente de convidados.
CREATE TABLE IF NOT EXISTS Guest
(
    Id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    Name VARCHAR(150) NOT NULL,
    ProfilePhotoUrl VARCHAR(2000) NULL,
    JobTitle VARCHAR(100) NULL,
    Company VARCHAR(150) NULL,
    LinkedInUrl VARCHAR(500) NULL,
    GitHubUrl VARCHAR(500) NULL,
    ShortDescription VARCHAR(1000) NULL,
    IsRetired BOOLEAN NOT NULL DEFAULT FALSE,
    UpdatedAt DATETIME(6) NULL,
    `Version` BIGINT NOT NULL DEFAULT 1
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci;

-- 3. Cria o relacionamento entre episódios e convidados.
CREATE TABLE IF NOT EXISTS EpisodeGuest
(
    EpisodeId INT UNSIGNED NOT NULL,
    GuestId INT NOT NULL,
    DisplayOrder INT NOT NULL,

    PRIMARY KEY (EpisodeId, GuestId),

    UNIQUE KEY IX_EpisodeGuest_EpisodeId_DisplayOrder
        (EpisodeId, DisplayOrder),

    INDEX IX_EpisodeGuest_GuestId_EpisodeId
        (GuestId, EpisodeId),

    CONSTRAINT FK_EpisodeGuest_Episode
        FOREIGN KEY (EpisodeId)
        REFERENCES Episode(Id)
        ON DELETE CASCADE,

    CONSTRAINT FK_EpisodeGuest_Guest
        FOREIGN KEY (GuestId)
        REFERENCES Guest(Id)
        ON DELETE RESTRICT
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci;

-- Depois de executar, valide:

SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 'Episode'
  AND COLUMN_NAME IN ('AudioUrl', 'Slug', 'DurationSeconds', 'Version');

SHOW CREATE TABLE Guest;
SHOW CREATE TABLE EpisodeGuest;

-- Este script não deve ainda adicionar NOT NULL, constraint ou índice único em Slug.
-- Isso será feito somente depois de preencher e validar os 202 episódios.

-- Próximo passo:
-- criar um script separado para preencher os Slugs dos episódios existentes
-- e inserir os dados das tabelas Guest e EpisodeGuest.
