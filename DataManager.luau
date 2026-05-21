local DataStoreService = game:GetService("DataStoreService")
local Players          = game:GetService("Players")

local PlayerStore    = DataStoreService:GetDataStore("PlayerData_v1")
local LeaderboardStore = DataStoreService:GetOrderedDataStore("DailyLeaderboard_v1")

local LEVEL_THRESHOLDS = {
	{ level = 1, minPts = 0,    name = "Recluta",  badge = "??" },
	{ level = 2, minPts = 100,  name = "Técnico",  badge = "??" },
	{ level = 3, minPts = 200, name = "Guardián",   badge = "???"  },
}

local DataManager = {}

-- Cache en memoria 
local cache = {} 

-- Devuelve el número de día actual  — para la racha
local function today()
	return math.floor(os.time() / 86400)
end

-- Calcula nivel según puntos acumulados
local function calcLevel(totalPoints)
	local lvl = LEVEL_THRESHOLDS[1]
	for _, t in ipairs(LEVEL_THRESHOLDS) do
		if totalPoints >= t.minPts then lvl = t end
	end
	return lvl
end

-- Datos por defecto para un jugador nuevo
local function defaultData()
	return {
		totalPoints  = 0,     
		level        = 1,     
		streak       = 0,      
		lastPlayDay  = -1,     
		dailyPoints  = 0,     
		lastDailyDay = -1,    
		username     = "???",  
	}
end



function DataManager.Load(player)
	local uid = tostring(player.UserId)
	local ok, result = pcall(function()
		return PlayerStore:GetAsync(uid)
	end)

	local data
	if ok and result then

		data = result
		for k, v in pairs(defaultData()) do
			if data[k] == nil then data[k] = v end
		end
	else
		if not ok then
			warn("[DataManager] ?? Error cargando datos de " .. player.Name .. ": " .. tostring(result))
		end
		data = defaultData()
	end

	data.username = player.Name
	cache[player.UserId] = data

	-- Sincronizar LeaderboardStore con puntos totales al cargar
	-- para que los puntos históricos aparezcan aunque no se haya jugado hoy
	if data.totalPoints > 0 then
		task.spawn(function()
			local key = tostring(player.UserId)
			pcall(function()
				LeaderboardStore:SetAsync(key, data.totalPoints)
			end)
		end)
	end

	print(string.format("[DataManager] ?? %s cargado | lvl=%d | total=%d | racha=%d",
		player.Name, data.level, data.totalPoints, data.streak))
	return data
end

function DataManager.Save(player)
	local data = cache[player.UserId]
	if not data then return end
	local uid = tostring(player.UserId)
	local ok, err = pcall(function()
		PlayerStore:SetAsync(uid, data)
	end)
	if not ok then
		warn("[DataManager] ?? Error guardando datos de " .. player.Name .. ": " .. tostring(err))
	else
		print("[DataManager] ?? Datos guardados para " .. player.Name)
	end
end


--  OBTENER DATOS (para otros scripts)

function DataManager.Get(player)
	return cache[player.UserId]
end

function DataManager.GetLevel(player)
	local data = cache[player.UserId]
	if not data then return LEVEL_THRESHOLDS[1] end
	return calcLevel(data.totalPoints)
end

function DataManager.GetLevelAndProfile(player)
	local data = cache[player.UserId]
	if not data then return nil end
	local lvlInfo = calcLevel(data.totalPoints)
	local nextThresh = nil
	for _, t in ipairs(LEVEL_THRESHOLDS) do
		if t.level > lvlInfo.level then
			nextThresh = t.minPts
			break
		end
	end
	return {
		level       = lvlInfo.level,
		levelName   = lvlInfo.name,
		badge       = lvlInfo.badge,
		totalPoints = data.totalPoints,
		streak      = data.streak,
		nextThresh  = nextThresh,
	}
end


--  Actualiza puntos, nivel, racha y leaderboard

function DataManager.RecordGame(player, pointsEarned)
	local data = cache[player.UserId]
	if not data then
		warn("[DataManager] ?? RecordGame sin datos para " .. player.Name)
		return {}
	end

	local prevLevel = data.level
	local d = today()


	data.totalPoints = data.totalPoints + pointsEarned

	-- -- Nivel -------------------------------------------------------------
	local lvlInfo    = calcLevel(data.totalPoints)
	data.level       = lvlInfo.level
	local leveledUp  = data.level > prevLevel

	-- -- Racha diaria ------------------------------------------------------
	if data.lastPlayDay == d then
		-- Ya jugó hoy, racha no cambia
	elseif data.lastPlayDay == d - 1 then
		-- Jugó ayer ? racha continúa
		data.streak = data.streak + 1
	else
		-- Rompió la racha (o primer día)
		data.streak = 1
	end
	data.lastPlayDay = d

	-- -- Puntos diarios (leaderboard) --------------------------------------
	if data.lastDailyDay ~= d then
		data.dailyPoints  = 0   -- resetear al nuevo día
		data.lastDailyDay = d
	end
	data.dailyPoints = data.dailyPoints + pointsEarned

	-- -- Actualizar leaderboard con puntos totales --------------------------
	task.spawn(function()
		local key = tostring(player.UserId)
		local ok1 = pcall(function()
			LeaderboardStore:SetAsync(key, data.totalPoints)
		end)
		-- Guardar metadata (nombre, insignia, racha) en el PlayerStore mismo
		-- (ya se guarda con DataManager.Save; el leaderboard la lee de ahí)
		if not ok1 then
			warn("[DataManager] ?? Error actualizando leaderboard para " .. player.Name)
		end
	end)

	-- -- Guardar -----------------------------------------------------------
	DataManager.Save(player)

	print(string.format("[DataManager] ?? %s | +%d pts | total=%d | nivel=%d%s | racha=%d",
		player.Name, pointsEarned, data.totalPoints, data.level,
		leveledUp and " ?? SUBIÓ!" or "", data.streak))

	return {
		levelUp      = leveledUp,
		newLevel     = lvlInfo,
		streak       = data.streak,
		totalPoints  = data.totalPoints,
		dailyPoints  = data.dailyPoints,
		prevLevel    = prevLevel,
	}
end



function DataManager.GetLeaderboard(requestingPlayer)
	-- Obtener top 10 del OrderedDataStore
	local topEntries = {}
	local ok, pages = pcall(function()
		return LeaderboardStore:GetSortedAsync(false, 10)
	end)

	if ok and pages then
		local okPage, pageData = pcall(function()
			return pages:GetCurrentPage()
		end)
		if okPage and pageData then
			for rank, entry in ipairs(pageData) do
				local uid   = tonumber(entry.key)
				local score = entry.value

				-- Buscar datos del jugador en el cache o en el PlayerStore
				local meta = cache[uid]
				local username, badge, streak = "Jugador", "??", 0

				if meta then
					username = meta.username
					badge    = calcLevel(meta.totalPoints).badge
					streak   = meta.streak
				else
					-- Intentar cargar del DataStore (puede fallar, best-effort)
					local okLoad, stored = pcall(function()
						return PlayerStore:GetAsync(tostring(uid))
					end)
					if okLoad and stored then
						username = stored.username or "Jugador"
						badge    = calcLevel(stored.totalPoints or 0).badge
						streak   = stored.streak or 0
					end
				end

				table.insert(topEntries, {
					rank     = rank,
					userId   = uid,
					username = username,
					score    = score,
					badge    = badge,
					streak   = streak,
				})
			end
		end
	else
		warn("[DataManager] ?? Error obteniendo leaderboard: " .. tostring(pages))
	end

	-- Posición del jugador solicitante
	local myRank  = nil
	local myScore = 0
	if requestingPlayer then
		local myData = cache[requestingPlayer.UserId]
		if myData then
			myScore = myData.totalPoints

			-- Buscar su posición aproximada en el top
			for _, e in ipairs(topEntries) do
				if e.userId == requestingPlayer.UserId then
					myRank = e.rank; break
				end
			end
			-- Si no está en el top 10, calcular posición con GetRankAsync
			if not myRank then
				local okRank, rankResult = pcall(function()
					return LeaderboardStore:GetRankAsync(tostring(requestingPlayer.UserId))
				end)
				if okRank and rankResult then
					myRank = rankResult
				end
			end
		end
	end

	return {
		entries  = topEntries,
		myRank   = myRank,
		myScore  = myScore,
	}
end

--  CICLO DE VIDA DE JUGADORES


Players.PlayerAdded:Connect(function(player)
	DataManager.Load(player)
end)

Players.PlayerRemoving:Connect(function(player)
	DataManager.Save(player)
	cache[player.UserId] = nil
end)

-- Cargar jugadores que ya están (por si el ModuleScript carga tarde)
for _, player in ipairs(Players:GetPlayers()) do
	if not cache[player.UserId] then
		DataManager.Load(player)
	end
end

-- Exponer constantes útiles para otros módulos
DataManager.LEVEL_THRESHOLDS = LEVEL_THRESHOLDS

return DataManager