package dev.sqdevs.substracker.design.theme

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CameraAlt
import androidx.compose.material.icons.rounded.Chat
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.DirectionsCar
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Flight
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Hub
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Mail
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.rounded.MenuBook
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Newspaper
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Phone
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material.icons.rounded.School
import androidx.compose.material.icons.rounded.Send
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.Storage
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material.icons.rounded.Tv
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material.icons.rounded.Work
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import dev.sqdevs.substracker.domain.logic.IconColorSpec
import dev.sqdevs.substracker.domain.logic.lookupIconColor

fun subscriptionIconVector(id: String): ImageVector = when (id) {
    "play" -> Icons.Rounded.PlayArrow
    "television" -> Icons.Rounded.Tv
    "film" -> Icons.Rounded.Movie
    "headphones" -> Icons.Rounded.Headphones
    "music" -> Icons.Rounded.MusicNote
    "game" -> Icons.Rounded.SportsEsports
    "cloud" -> Icons.Rounded.Cloud
    "globe" -> Icons.Rounded.Public
    "server" -> Icons.Rounded.Dns
    "drive" -> Icons.Rounded.Storage
    "wifi" -> Icons.Rounded.Wifi
    "network" -> Icons.Rounded.Hub
    "work" -> Icons.Rounded.Work
    "code" -> Icons.Rounded.Code
    "sparkles" -> Icons.Rounded.AutoAwesome
    "chip" -> Icons.Rounded.Memory
    "terminal" -> Icons.Rounded.Terminal
    "grid" -> Icons.Rounded.GridView
    "book" -> Icons.Rounded.MenuBook
    "study" -> Icons.Rounded.School
    "news" -> Icons.Rounded.Newspaper
    "pencil" -> Icons.Rounded.Edit
    "palette" -> Icons.Rounded.Palette
    "camera" -> Icons.Rounded.PhotoCamera
    "chat" -> Icons.Rounded.Chat
    "send" -> Icons.Rounded.Send
    "mail" -> Icons.Rounded.Mail
    "phone" -> Icons.Rounded.Phone
    "lock" -> Icons.Rounded.Lock
    "key" -> Icons.Rounded.Key
    "card" -> Icons.Rounded.CreditCard
    "cart" -> Icons.Rounded.ShoppingCart
    "home" -> Icons.Rounded.Home
    "car" -> Icons.Rounded.DirectionsCar
    "flight" -> Icons.Rounded.Flight
    "heart" -> Icons.Rounded.Favorite
    "camera_alt" -> Icons.Rounded.CameraAlt
    else -> Icons.Rounded.CreditCard
}

fun iconColorSpec(id: String?): IconColorSpec = lookupIconColor(id)
fun iconColor(id: String?, dark: Boolean): Color {
    val spec = lookupIconColor(id)
    return Color(if (dark) spec.dark else spec.light)
}
