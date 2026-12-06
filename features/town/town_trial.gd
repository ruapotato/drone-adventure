extends "res://features/poi/poi_trial.gd"
## The Sutherlin hoop line: features/poi/poi_trial.gd's rings and gate
## logic, paid by the hoop rules (features/hoops/hoop_rules.gd run_pay):
## the first finish pays every second under par x the multiplier plus the
## completion bonus; after that only the seconds you beat your own best by
## (plus a small repeat bonus), so re-flying it is not a farm.
##
## The manager (town.gd) keeps the best in drone.inventory["town"]["trial"]
## = {"time": best seconds, "saved": best seconds under par}.

const HoopRules = preload("res://features/hoops/hoop_rules.gd")


func finish() -> void:
	var t = snappedf(race_time, 0.01)
	var par = float(data.par)
	var d = float(data.get("rule_d", 0.25))
	var saved = maxf(0.0, par - t)
	var best = manager.trial_record()
	var best_saved = float(best.get("saved", -1.0)) if not best.is_empty() else -1.0
	var r = HoopRules.run_pay(saved, d, best_saved)
	var pay = int(r[1]) + int(r[2])
	var lines = ["%s: %.2f s  (par %.1f s)" % [data.name, t, par]]
	if best_saved < 0.0:
		lines.append("First finish: %.2f s under par x%.1f + %d" % [saved, HoopRules.multiplier(d), int(r[2])])
	elif float(r[0]) > 0.0:
		lines.append("New best by %.2f s x%.1f + %d" % [float(r[0]), HoopRules.multiplier(d), int(r[2])])
	else:
		lines.append("Best is %.2f s: beat it for more than the +%d" % [float(best.get("time", t)), int(r[2])])
	lines.append("+%d crystals" % pay)
	manager.trial_finished(self, t, pay, saved)
	manager.sound("finish")
	manager.toast("\n".join(lines), 6.0)
	_end()


func update_label() -> void:
	var best = manager.trial_record() if manager else {}
	var t = "%s\n" % str(data.name).to_upper()
	t += "Hoop line   Par %.1f s\n" % float(data.par)
	if not best.is_empty():
		t += "Best %.2f s\n" % float(best.time)
	t += "Fly through the green ring"
	label.text = t


func _update_hud() -> void:
	var best = manager.trial_record()
	var info = "Ring %d / %d" % [next_i, centers.size() - 1]
	info += ("    Best %.2f s" % float(best.time)) if not best.is_empty() else ("    Par %.1f s" % float(data.par))
	manager.trial_hud(self, "%.2f" % race_time, info, centers[next_i], "Ring %d" % next_i)
