class_name EconomyService
extends RefCounted
## Экономика: начисление наград и траты. Валюты не становятся отрицательными.

signal granted(coins: int, xp: int, stars: int)
signal rejected(reason: String)

var profile: PlayerProfile


func _init(player_profile: PlayerProfile) -> void:
        profile = player_profile


## Начислить награду (только неотрицательные значения).
## Возвращает словарь фактически начисленного.
func grant(coins: int, xp: int, stars: int = 0) -> Dictionary:
        var c := maxi(coins, 0)
        var x := maxi(xp, 0)
        var s := maxi(stars, 0)
        profile.add_coins(c)
        profile.add_xp(x)
        profile.add_stars(s)
        var result := {"coins": c, "xp": x, "stars": s}
        granted.emit(c, x, s)
        return result


## Потратить монеты. true — только если сумма корректна и монет достаточно.
func try_spend_coins(amount: int) -> bool:
        if amount < 0:
                rejected.emit("negative_amount")
                return false
        if profile.coins < amount:
                rejected.emit("not_enough_coins")
                return false
        profile.add_coins(-amount)
        return true


## Потратить звёзды (ремонт комнаты). true — только если сумма корректна
## и звёзд достаточно; звёзды не могут стать отрицательными.
## UI не изменяет player.stars напрямую — только через этот метод.
func try_spend_stars(amount: int) -> bool:
        if amount < 0:
                rejected.emit("negative_amount")
                return false
        if profile.stars < amount:
                rejected.emit("not_enough_stars")
                return false
        profile.add_stars(-amount)
        return true
