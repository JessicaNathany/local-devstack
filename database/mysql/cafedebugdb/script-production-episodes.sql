-- ============================================================
-- Café Debug - Atualização inicial do schema de produção
-- Executar após backup validado do banco
-- ============================================================

-- Tabelas Guest e EpisodeGuest criadas, colunas adicionadas SeriesEpisodeNumber, IsEnglish, Version e Slug

-- Este script não deve ainda adicionar NOT NULL, constraint ou índice único em Slug.
-- Isso será feito somente depois de preencher e validar os 202 episódios.

-- Próximo passo:
-- e inserir os dados das tabelas Guest e EpisodeGuest.
