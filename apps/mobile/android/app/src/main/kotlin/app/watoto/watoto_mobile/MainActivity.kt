package app.watoto.watoto_mobile

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var billingClient: BillingClient? = null
    private var pendingPurchaseResult: MethodChannel.Result? = null
    private var pendingSpeechResult: MethodChannel.Result? = null
    private val speechRequestCode = 7401

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.watoto/speech"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "listenOnce" -> {
                    val lang = call.argument<String>("lang") ?: "en"
                    pendingSpeechResult?.success(null)
                    pendingSpeechResult = result
                    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                        putExtra(
                            RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                            RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                        )
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
                        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    }
                    try {
                        startActivityForResult(intent, speechRequestCode)
                    } catch (_: ActivityNotFoundException) {
                        pendingSpeechResult = null
                        result.success(null)
                    }
                }
                "stop" -> {
                    finishActivity(speechRequestCode)
                    pendingSpeechResult?.success(null)
                    pendingSpeechResult = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.watoto.iap"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "buy" -> {
                    val productId = call.argument<String>("productId")
                    val accountToken = call.argument<String>("accountToken")
                    if (productId.isNullOrBlank()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    startPurchase(productId, accountToken, result)
                }
                "restore" -> restorePurchases(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureBillingClient(onReady: (BillingClient?) -> Unit) {
        val existing = billingClient
        if (existing != null && existing.isReady) {
            onReady(existing)
            return
        }
        val client = existing ?: BillingClient.newBuilder(this)
            .setListener { billingResult, purchases ->
                handlePurchasesUpdated(billingResult, purchases)
            }
            .enablePendingPurchases(
                PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()
            )
            .build()
            .also { billingClient = it }

        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(billingResult: BillingResult) {
                if (billingResult.responseCode == BillingClient.BillingResponseCode.OK) {
                    onReady(client)
                } else {
                    onReady(null)
                }
            }

            override fun onBillingServiceDisconnected() {
                // Reconnects on next ensureBillingClient call.
            }
        })
    }

    private fun startPurchase(
        productId: String,
        accountToken: String?,
        result: MethodChannel.Result
    ) {
        if (pendingPurchaseResult != null) {
            result.success(null)
            return
        }
        ensureBillingClient { client ->
            if (client == null) {
                result.success(null)
                return@ensureBillingClient
            }
            val subsList = listOf(
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(productId)
                    .setProductType(BillingClient.ProductType.SUBS)
                    .build()
            )
            val subsParams = QueryProductDetailsParams.newBuilder()
                .setProductList(subsList)
                .build()
            client.queryProductDetailsAsync(subsParams) { queryResult, detailsList ->
                val details = detailsList.firstOrNull()
                val offerToken = details?.subscriptionOfferDetails?.firstOrNull()?.offerToken
                if (queryResult.responseCode == BillingClient.BillingResponseCode.OK &&
                    details != null &&
                    offerToken != null
                ) {
                    val productDetailsParams =
                        BillingFlowParams.ProductDetailsParams.newBuilder()
                            .setProductDetails(details)
                            .setOfferToken(offerToken)
                            .build()
                    launchBilling(client, productDetailsParams, accountToken, result)
                    return@queryProductDetailsAsync
                }

                // Fallback to one-time/consumable INAPP products (e.g. Play Credits).
                val inappList = listOf(
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(productId)
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build()
                )
                val inappParams = QueryProductDetailsParams.newBuilder()
                    .setProductList(inappList)
                    .build()
                client.queryProductDetailsAsync(inappParams) { inappResult, inappDetailsList ->
                    val inappDetails = inappDetailsList.firstOrNull()
                    if (inappResult.responseCode != BillingClient.BillingResponseCode.OK ||
                        inappDetails == null
                    ) {
                        runOnUiThread { result.success(null) }
                        return@queryProductDetailsAsync
                    }
                    val productDetailsParams =
                        BillingFlowParams.ProductDetailsParams.newBuilder()
                            .setProductDetails(inappDetails)
                            .build()
                    launchBilling(client, productDetailsParams, accountToken, result)
                }
            }
        }
    }

    private fun launchBilling(
        client: BillingClient,
        productDetailsParams: BillingFlowParams.ProductDetailsParams,
        accountToken: String?,
        result: MethodChannel.Result
    ) {
        val flowBuilder = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(productDetailsParams))
        if (!accountToken.isNullOrBlank()) {
            flowBuilder.setObfuscatedAccountId(accountToken)
        }
        runOnUiThread {
            pendingPurchaseResult = result
            val launchResult = client.launchBillingFlow(this, flowBuilder.build())
            if (launchResult.responseCode != BillingClient.BillingResponseCode.OK) {
                pendingPurchaseResult = null
                result.success(null)
            }
        }
    }

    private fun handlePurchasesUpdated(
        billingResult: BillingResult,
        purchases: MutableList<Purchase>?
    ) {
        val callback = pendingPurchaseResult ?: return
        pendingPurchaseResult = null

        if (billingResult.responseCode != BillingClient.BillingResponseCode.OK || purchases.isNullOrEmpty()) {
            runOnUiThread { callback.success(null) }
            return
        }

        val purchased = purchases.firstOrNull {
            it.purchaseState == Purchase.PurchaseState.PURCHASED
        }
        if (purchased == null) {
            runOnUiThread { callback.success(null) }
            return
        }

        val isConsumable = purchased.products.any { it.startsWith("watoto.credits.") }
        if (isConsumable) {
            val consumeParams = ConsumeParams.newBuilder()
                .setPurchaseToken(purchased.purchaseToken)
                .build()
            billingClient?.consumeAsync(consumeParams) { _, _ -> /* allow repeat credit purchases */ }
        } else if (!purchased.isAcknowledged) {
            val ackParams = AcknowledgePurchaseParams.newBuilder()
                .setPurchaseToken(purchased.purchaseToken)
                .build()
            billingClient?.acknowledgePurchase(ackParams) { /* best-effort ack */ }
        }

        runOnUiThread {
            callback.success(
                mapOf(
                    "platform" to "android",
                    "receipt" to purchased.purchaseToken
                )
            )
        }
    }

    private fun restorePurchases(result: MethodChannel.Result) {
        ensureBillingClient { client ->
            if (client == null) {
                result.success(null)
                return@ensureBillingClient
            }
            val params = QueryPurchasesParams.newBuilder()
                .setProductType(BillingClient.ProductType.SUBS)
                .build()
            client.queryPurchasesAsync(params) { billingResult, purchases ->
                val active = if (billingResult.responseCode == BillingClient.BillingResponseCode.OK) {
                    purchases.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED }
                } else {
                    null
                }
                runOnUiThread {
                    if (active == null) {
                        result.success(null)
                    } else {
                        result.success(
                            mapOf(
                                "platform" to "android",
                                "receipt" to active.purchaseToken
                            )
                        )
                    }
                }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == speechRequestCode) {
            val matches = if (resultCode == Activity.RESULT_OK) {
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            } else {
                null
            }
            pendingSpeechResult?.success(matches?.firstOrNull())
            pendingSpeechResult = null
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        billingClient?.endConnection()
        billingClient = null
        super.onDestroy()
    }
}
