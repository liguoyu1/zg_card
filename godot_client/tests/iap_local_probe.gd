extends Node
## iOS 本地 StoreKit 判定回归：Debug 构建下「没有 Apple 交易号」= Xcode .storekit 本地测试交易。
## 这条判定决定「本地测试发放」还是「报核验失败」，误判会把正式包变成白送钻石，必须锁住。


func _ready() -> void:
	var cases: Array = [
		[{"transactionId": ""}, true],
		[{"transactionId": "0"}, true],
		[{"transactionId": "2000000123456789"}, false],
	]
	var ok := 0
	for c: Array in cases:
		var got: bool = Iap._is_local_store_test(c[0])
		print("  tx=%-20s expect=%-5s got=%-5s" % [str(c[0]["transactionId"]), str(c[1]), str(got)])
		if got == bool(c[1]):
			ok += 1
	print("IAP LOCAL %s (%d/%d)" % ["PASS" if ok == cases.size() else "FAIL", ok, cases.size()])
	get_tree().quit(0 if ok == cases.size() else 1)
