-- WorldManager.lua · ModuleScript · ServerStorage
-- Controla en qué mundo está cada jugador y maneja las transiciones.
-- Mundo 1 = Cuarentena (ya existente)
-- Mundo 2 = Laboratorio Infectado
-- Mundo 3 = Núcleo del BUG-19
-- ---------------------------------------------------------------------------

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

-- -- RemoteEvents (se crean si no existen) -----------------------------------
local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local WorldChangedEvent    = evt("WorldChangedEvent")       -- servidor ? cliente: cambio de mundo
local TransitionEvent      = evt("TransitionEvent")         -- servidor ? cliente: animación transición

-- -- Estado por jugador -------------------------------------------------------
-- playerWorlds[userId] = { world=1|2|3, completedWorlds={} }
local playerWorlds = {}

-- -- Posiciones de spawn por mundo --------------------------------------------
-- Coinciden con las puertas de entrada a cada mundo
local SPAWN_POSITIONS = {
	[1] = Vector3.new(10, 3.5, 44),       -- Spawn Mundo 1 (guard control post beside checkpoint)
	[2] = Vector3.new(115, 2, 30),       -- Spawn Mundo 2 (inside lab, past airlock)
	[3] = Vector3.new(450, 4, 48),       -- Spawn Mundo 3 (entrada abierta del NEXUS)
}

local WorldManager = {}

-- -----------------------------------------------------------------------------
-- Inicializar jugador
-- -----------------------------------------------------------------------------
function WorldManager.InitPlayer(player)
	playerWorlds[player.UserId] = {
		world            = 1,
		completedWorlds  = {},
	}
end

function WorldManager.RemovePlayer(player)
	playerWorlds[player.UserId] = nil
end

-- -----------------------------------------------------------------------------
-- Obtener mundo actual del jugador
-- -----------------------------------------------------------------------------
function WorldManager.GetWorld(player)
	local d = playerWorlds[player.UserId]
	return d and d.world or 1
end

-- -----------------------------------------------------------------------------
-- Marcar mundo como completado y pasar al siguiente
-- -----------------------------------------------------------------------------
function WorldManager.CompleteWorld(player, worldNum, callback)
	local d = playerWorlds[player.UserId]
	if not d then return end

	d.completedWorlds[worldNum] = true

	if worldNum == 1 then
		-- Mundo 1 ? 2: el jugador camina hasta la salida y toca el trigger.
		-- Solo marcamos completado; la teletransportación al laboratorio
		-- la maneja MainGame cuando el jugador toca World1ExitTrigger.
		d.world = 2
		if callback then callback() end

	elseif worldNum == 2 then
		-- Mundo 2 ? 3: el jugador CAMINA por el puente de plataformas flotantes.
		-- Solo abrimos la barrera y avisamos. La teletransportación al Núcleo
		-- ocurre cuando el jugador toca el NucleusTrigger al final del puente.
		-- NO enviamos WorldChangedEvent aquí — se envía cuando el jugador
		-- realmente llega al puente (NexusTrigger), para que el HUD del Mundo 2
		-- siga funcionando durante la caminata al puente.
		d.world = 3
		if callback then callback() end
	end
end

-- -----------------------------------------------------------------------------
-- Reset completo de un jugador (nueva partida)
-- -----------------------------------------------------------------------------
function WorldManager.ResetPlayer(player)
	playerWorlds[player.UserId] = {
		world           = 1,
		completedWorlds = {},
	}
end

-- -----------------------------------------------------------------------------
-- Obtener mundos completados por un jugador
-- -----------------------------------------------------------------------------
function WorldManager.GetCompletedWorlds(player)
	local d = playerWorlds[player.UserId]
	return d and d.completedWorlds or {}
end

-- -----------------------------------------------------------------------------
-- Obtener spawn position para un mundo
-- -----------------------------------------------------------------------------
function WorldManager.GetSpawnPosition(worldNum)
	return SPAWN_POSITIONS[worldNum] or SPAWN_POSITIONS[1]
end

return WorldManager