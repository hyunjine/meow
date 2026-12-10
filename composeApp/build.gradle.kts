import org.jetbrains.compose.desktop.application.dsl.TargetFormat

plugins {
    alias(libs.plugins.kotlin.multiplatform)
    alias(libs.plugins.compose.multiplatform)
    alias(libs.plugins.compose.compiler)
    alias(libs.plugins.kotlin.serialization)
}

kotlin {
    jvm("desktop")

    // #165 아이폰 앱. Xcode(iosApp/) 의 embedAndSignAppleFrameworkForXcode 빌드 단계가 이 프레임워크를 만든다.
    listOf(iosArm64(), iosSimulatorArm64()).forEach { target ->
        target.binaries.framework {
            baseName = "ComposeApp"
            isStatic = true
            binaryOption("bundleId", "com.aivn.meow.ComposeApp")
        }
    }

    sourceSets {
        val desktopMain by getting

        commonMain.dependencies {
            implementation(libs.compose.runtime)
            implementation(libs.compose.foundation)
            implementation(libs.compose.material3)
            implementation(libs.compose.material.icons.extended)
            implementation(libs.compose.ui)
            implementation(libs.compose.components.resources)
            implementation(libs.kyant.backdrop)
            implementation(libs.kyant.shapes)
            implementation(libs.markdown.renderer)
            implementation(libs.markdown.renderer.m3)
            implementation(libs.kotlinx.serialization.json)
            implementation(libs.kotlinx.datetime)
            implementation(libs.supabase.realtime)
            implementation(libs.supabase.postgrest)
            implementation(libs.ktor.client.core)
            implementation(libs.ktor.client.content.negotiation)
            implementation(libs.ktor.serialization.kotlinx.json)
        }
        commonTest.dependencies {
            implementation(kotlin("test"))
        }
        desktopMain.dependencies {
            implementation(compose.desktop.currentOs)
            implementation(libs.kotlinx.coroutines.swing)
            implementation(libs.ktor.client.cio)
        }
        iosMain.dependencies {
            implementation(libs.ktor.client.darwin)
        }
        val desktopTest by getting {
            dependencies {
                // #161 SelectionContainer 복사 · 단축키 UI 테스트 (runComposeUiTest)
                implementation(libs.compose.ui.test)
            }
        }
    }
}

// macOS 알림용 헬퍼 앱(Meow Notifier.app). 앱 리소스 디렉터리(macos/)에 만들어 두면 run/패키징 모두에 포함되고,
// 런타임에 compose.application.resources.dir 에서 찾아 ~/Library/Application Support/meow 로 설치한다.
val notifierResourcesDir = layout.buildDirectory.dir("notifier-resources")
val buildMacNotifier by tasks.registering(Exec::class) {
    group = "build"
    description = "Builds Meow Notifier.app (Swift, UserNotifications) for macOS notifications."
    val notifierSrc = file("notifier")
    val icns = file("icons/meow.icns")
    val appDir = notifierResourcesDir.get().dir("macos/Meow Notifier.app").asFile
    inputs.dir(notifierSrc)
    inputs.file(icns)
    outputs.dir(appDir)
    onlyIf { System.getProperty("os.name").contains("Mac", ignoreCase = true) }
    commandLine("bash", File(notifierSrc, "build.sh").absolutePath, appDir.absolutePath, icns.absolutePath)
}
tasks.matching { it.name == "prepareAppResources" }.configureEach { dependsOn(buildMacNotifier) }

compose.desktop {
    application {
        mainClass = "com.aivn.meow.MainKt"
        // 메뉴 바(트레이) 아이콘을 템플릿 이미지로 — 다크/라이트 메뉴 바에 맞춰 색이 바뀐다 (JDK 21+).
        jvmArgs += listOf("-Dapple.awt.enableTemplateImages=true")
        // ./gradlew run 처럼 .app 없이 실행해도 Dock 에 java, 메뉴 바에 MainKt 대신 Meow 로 보이게 한다.
        jvmArgs += listOf("-Xdock:name=Meow", "-Dapple.awt.application.name=Meow")
        // #185 트랙패드 핀치(com.apple.eawt.event 제스처 API)를 리플렉션으로 쓰기 위해 내보낸다.
        jvmArgs += listOf("--add-exports=java.desktop/com.apple.eawt.event=ALL-UNNAMED")

        nativeDistributions {
            targetFormats(TargetFormat.Dmg)
            packageName = "Meow"
            packageVersion = "1.8.1"
            description = "Personal PR review dashboard for Team-AIVN"
            copyright = "© 2026 aivn"
            vendor = "aivn"
            appResourcesRootDir.set(notifierResourcesDir)

            macOS {
                bundleID = "com.aivn.meow"
                dockName = "Meow"
                // scripts/make-icns.sh 로 app_icon.png(1024) 에서 생성
                iconFile.set(project.file("icons/meow.icns"))
            }
        }
    }
}
