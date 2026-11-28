import { createClient } from "../utils/supabase/client";
import { Expert, Profile, Community, Post, Comment, Vote } from "../utils/supabase/models";
import { compressImage, IMAGE_PRESETS } from "../utils/uploadImage";

// Helper function to get supabase client (lazy initialization)
const getSupabase = () => createClient();

export const profileService = {
    async getUserProfile(userId: string): Promise<Profile> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .select("*")
            .eq("user_id", userId)
            .single();

        if (error) throw error;

        return data;
    },

    async createUserProfile (
        profile: Omit<Profile, "user_id" | "is_expert" | "created_at" | "is_suspended">,
        userId: string,
    ): Promise<Profile> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .upsert([{ ...profile, user_id: userId }], { onConflict: "user_id" })
            .select()
            .single();
        
        if (error) throw error;

        return data;
    },

    async uploadProfilePicture(file: File, userId: string): Promise<string> {
        const supabase = getSupabase();
        
        if (!file.type.startsWith('image/')) {
            throw new Error('File must be an image');
        }

        const maxSize = 5 * 1024 * 1024;
        if (file.size > maxSize) {
            throw new Error('File size must be less than 5MB');
        }

        // Avatars render on every post and comment, so shrink them before upload.
        const blob = await compressImage(file, IMAGE_PRESETS.avatar);
        const fileExt = blob === file
            ? file.name.split('.').pop()
            : (blob.type === 'image/webp' ? 'webp' : 'jpg');
        const timestamp = Date.now();
        const filePath = `${userId}/${timestamp}.${fileExt}`;

        const { error: uploadError } = await supabase.storage
            .from('profile-pictures')
            .upload(filePath, blob, {
                cacheControl: '31536000', // unique path per upload, so it can be cached for a year
                contentType: blob.type || file.type,
                upsert: false
            });

        if (uploadError) throw uploadError;

        return filePath;
    },

    async deleteProfilePicture(filePath: string): Promise<void> {
        const supabase = getSupabase();
        
        const { error } = await supabase.storage
            .from('profile-pictures')
            .remove([filePath]);

        if (error) throw error;
    },

    async uploadDefaultAvatar(avatarPath: string, userId: string): Promise<string> {
        const supabase = getSupabase();
        
        try {
            // Convert relative path to absolute URL for fetching
            const baseUrl = typeof window !== 'undefined' 
                ? window.location.origin 
                : process.env.NEXT_PUBLIC_SITE_URL || '';
            const fullUrl = avatarPath.startsWith('http') 
                ? avatarPath 
                : `${baseUrl}${avatarPath}`;
            
            // Fetch the default avatar image from the public folder
            const response = await fetch(fullUrl);
            if (!response.ok) {
                throw new Error(`Failed to fetch default avatar: ${response.statusText}`);
            }
            
            // Convert the response to a blob
            const blob = await response.blob();
            
            // Get the file extension from the path
            const fileExt = avatarPath.split('.').pop() || 'png';
            const timestamp = Date.now();
            const filePath = `${userId}/${timestamp}.${fileExt}`;
            
            // Convert blob to File for upload
            const fileName = avatarPath.split('/').pop() || `avatar.${fileExt}`;
            const file = new File([blob], fileName, { type: blob.type || 'image/png' });
            
            // Upload to Supabase storage
            const { error: uploadError } = await supabase.storage
                .from('profile-pictures')
                .upload(filePath, file, {
                    cacheControl: '3600',
                    upsert: false
                });

            if (uploadError) throw uploadError;

            return filePath;
        } catch (error) {
            throw new Error(`Failed to upload default avatar: ${error instanceof Error ? error.message : 'Unknown error'}`);
        }
    },

    getProfilePictureUrl(filePath: string | null): string | null {
        if (!filePath) return null;
        
        // All profile pictures should now be in the bucket, but keep this check for backwards compatibility
        if (filePath.startsWith('/')) {
            return filePath;
        }
        
        // Get the public URL from Supabase storage
        const supabase = getSupabase();
        const { data } = supabase.storage
            .from('profile-pictures')
            .getPublicUrl(filePath);

        return data.publicUrl;
    },
}

export const expertService = {
    async getExpert(userId: string): Promise<Expert> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("experts")
            .select("*")
            .eq("user_id", userId)
            .single();

		if (error && error.code !== "PGRST116") { 
            throw new Error(error.message);
        }

        return data || null;
    },

    async createExpert (
        expert: Omit<Expert, "expert_id" | "is_verified" | "verified_at">
    ) : Promise<Expert> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("experts")
            .insert(expert)
            .select()
            .single();
        
		if (error) throw new Error(error.message);

        return data;
    },

    async uploadFile(file: File, userId: string): Promise<string> {
        const supabase = getSupabase();
        
        const allowedMimeTypes = [
            "application/pdf",
            "application/msword",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "image/jpeg",
            "image/png",
        ];

        if (!allowedMimeTypes.includes(file.type)) {
            throw new Error("Unsupported file type");
        }

        const maxSize = 10 * 1024 * 1024;
        if (file.size > maxSize) {
            throw new Error("File size must be less than 10MB");
        }

        const fileExt = file.name.split('.').pop();
        const timestamp = Date.now();
        const filePath = `${userId}/${timestamp}.${fileExt}`;

        const { error: uploadError } = await supabase.storage
            .from("expert-files") 
            .upload(filePath, file, {
                cacheControl: "3600",
                upsert: false
            });

        if (uploadError) throw uploadError;

        return filePath;
    },

    async deleteFile(filePath: string): Promise<void> {
        const supabase = getSupabase();
        
        const { error } = await supabase.storage
            .from('expert-files')
            .remove([filePath]);

        if (error) throw error;
    },

    getFileUrl(filePath: string | null): string | null {
        if (!filePath) return null;
        
        const supabase = getSupabase();
        const { data } = supabase.storage
            .from('expert-files')
            .getPublicUrl(filePath);

        return data.publicUrl;
    },
}

export const communityService = {
    async getUserCommunities(userId: string): Promise<Community[]> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("community_members")
            .select(`
                communities (
                    community_id,
                    created_by,
                    community_name,
                    created_at,
                    member_count,
                    active_members,
                    location
                )
            `)
            .eq("user_id", userId);

        if (error) throw error;

        // Extract communities from the nested structure
        return data?.map((item: any) => item.communities).filter(Boolean) || [];
    },

    async getAllCommunities(): Promise<Community[]> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("communities")
            .select("*")
            .order("member_count", { ascending: false })
            .limit(10);

        if (error) throw error;

        return data || [];
    },

    async createCommunity(communityData: {
        community_name: string;
        location?: string;
        created_by: string;
    }): Promise<Community> {
        const supabase = getSupabase();
        // Create the community
        const { data: community, error: communityError } = await supabase
            .from("communities")
            .insert([{
                community_name: communityData.community_name,
                location: communityData.location || null,
                created_by: communityData.created_by,
                member_count: 1,
                active_members: 1
            }])
            .select()
            .single();

        if (communityError) {
            console.error('Error creating community:', communityError);
            throw new Error(communityError.message || 'Failed to create community');
        }

        // Add creator as a member
        const { error: memberError } = await supabase
            .from("community_members")
            .insert([{
                user_id: communityData.created_by,
                community_id: community.community_id,
                community_role: true, // true = admin/moderator
                is_active: true
            }]);

        if (memberError) {
            console.error('Error adding member:', memberError);
            // Try to rollback - delete the community if member insertion fails
            await supabase.from("communities").delete().eq("community_id", community.community_id);
            throw new Error(memberError.message || 'Failed to add user to community');
        }

        return community;
    },
}

export const postService = {
    async getPosts(limit: number = 20): Promise<Post[]> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("posts")
            .select("*")
            .order("created_at", { ascending: false })
            .limit(limit);

        if (error) throw error;

        return data || [];
    },

    async getPostsByUser(userId: string): Promise<Post[]> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("posts")
            .select(`
                *,
                user_profiles!posts_user_id_fkey (
                    user_id,
                    username,
                    name,
                    profile_picture
                ),
                communities!posts_community_id_fkey (
                    community_id,
                    community_name
                )
            `)
            .eq("user_id", userId)
            .order("created_at", { ascending: false });

        if (error) throw error;

        return data || [];
    },

    async getPostsByCommunity(communityId: string, limit: number = 20): Promise<Post[]> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("posts")
            .select(`
                *,
                user_profiles!posts_user_id_fkey (
                    user_id,
                    username,
                    name,
                    profile_picture
                ),
                communities!posts_community_id_fkey (
                    community_id,
                    community_name
                )
            `)
            .eq("community_id", communityId)
            .order("created_at", { ascending: false })
            .limit(limit);

        if (error) throw error;

        return data || [];
    },
}

export const voteService = {
    async getPostVotes(postId: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("votes")
            .select("vote_type")
            .eq("post_id", postId);

        if (error) throw error;

        const upvotes = data?.filter((v: any) => v.vote_type === 'upvote').length || 0;
        const downvotes = data?.filter((v: any) => v.vote_type === 'downvote').length || 0;

        return { upvotes, downvotes };
    },

    async getUserVote(userId: string, postId: string): Promise<'upvote' | 'downvote' | null> {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("votes")
            .select("vote_type")
            .eq("user_id", userId)
            .eq("post_id", postId)
            .maybeSingle();

        if (error) throw error;

        return data?.vote_type as 'upvote' | 'downvote' | null;
    },

    async castVote(userId: string, postId: string, voteType: 'upvote' | 'downvote') {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("votes")
            .upsert({
                user_id: userId,
                post_id: postId,
                vote_type: voteType,
                updated_at: new Date().toISOString(),
            }, {
                onConflict: 'user_id,post_id'
            })
            .select()
            .single();

        if (error) throw error;
    },

    async removeVote(userId: string, postId: string) {
        const supabase = getSupabase();
        const { error } = await supabase
            .from("votes")
            .delete()
            .eq("user_id", userId)
            .eq("post_id", postId);

        if (error) throw error;
    },
}

export const adminService = {
    async getTotalUsers() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .select("*")

        if (error) throw new Error(error.message);
        return data;
    },

    async getActiveUsers() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .select("*")
            .eq("is_suspended", false);

        if (error) throw new Error(error.message);
        return data;
    },

    async getSuspendedUsers() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .select("*")
            .eq("is_suspended", true);

        if (error) throw new Error(error.message);
        return data;
    },

    async getVerifiedExperts() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("experts")
            .select("*")
            .eq("is_verified", true);

        if (error) throw new Error(error.message);
        return data;
    },

    async getPendingExperts() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("experts")
            .select("*")
            .eq("is_verified", false);

        if (error) throw new Error(error.message);
        return data;
    },

    async approveExpert(expert_id: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("experts")
            .update({ is_verified: "true", verified_at: new Date().toISOString() })
            .eq("expert_id", expert_id);

        if (error) throw new Error(error.message);
        return data;
    },

    async rejectExpert(expert_id: string) {
        const supabase = getSupabase();
        const { data: expertData, error: fetchError } = await supabase
            .from("experts")
            .select("user_id")
            .eq("expert_id", expert_id)
            .single();

        if (fetchError) throw new Error(fetchError.message);
        const userId = expertData.user_id;

        const { error: deleteError } = await supabase
            .from("experts")
            .delete()
            .eq("expert_id", expert_id);

        if (deleteError) throw new Error(deleteError.message);

        const { error: updateError } = await supabase
            .from("user_profiles")
            .update({ is_expert: false })
            .eq("user_id", userId);

        if (updateError) throw new Error(updateError.message);

        return true;
    },

    async activateUser(user_id: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .update({ is_suspended: false })
            .eq("user_id", user_id);

        if (error) throw new Error(error.message);
        return data;
    },

    async suspendUser(user_id: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("user_profiles")
            .update({ is_suspended: true })
            .eq("user_id", user_id);

        if (error) throw new Error(error.message);
        return data;
    },

    async getTotalReports() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("reports")
            .select("*")

        if (error) throw new Error(error.message);
        return data;
    },

    async getUndismissedReports() {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("reports")
            .select("*")
            .eq("is_dismissed", false);

        if (error) throw new Error(error.message);
        return data;
    },

    async getPost(postId: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("posts")
            .select("*")
            .eq("post_id", postId);

        if (error) {
            throw new Error(error.message);
        }

        console.log("Post data returned:", data);
        return data;
    },

    async getComment(commentId: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("comments")
            .select("*")
            .eq("comment_id", commentId);

        if (error) {
            throw new Error(error.message);
        }

        return data;
    },

    async removeVote(userId: string, postId: string) {
        const supabase = getSupabase();
        const { error } = await supabase
            .from("votes")
            .delete()
            .eq("user_id", userId)
            .eq("post_id", postId);

        if (error) throw error;
    },
    async dismissReport(reportId: string) {
        const supabase = getSupabase();
        const { data, error } = await supabase
            .from("reports")
            .update({ is_dismissed: true })
            .eq("id", reportId);

        if (error) throw new Error(error.message);
        return data;
    },

    async getAnalytics() {
        const supabase = getSupabase();
        
        const [users, experts, posts, comments, votes, reports, communities] = await Promise.all([
            supabase.from("user_profiles").select("user_id, created_at, is_suspended, is_expert"),
            supabase.from("experts").select("expert_id, is_verified, verified_at"),
            supabase.from("posts").select("post_id, created_at"),
            supabase.from("comments").select("comment_id, created_at"),
            supabase.from("votes").select("vote_id, created_at, vote_type"),
            supabase.from("reports").select("id, reported_at, is_dismissed, type"),
            supabase.from("communities").select("community_id, created_at, member_count"),
        ]);

        if (users.error) throw new Error(users.error.message);
        if (experts.error) throw new Error(experts.error.message);
        if (posts.error) throw new Error(posts.error.message);
        if (comments.error) throw new Error(comments.error.message);
        if (votes.error) throw new Error(votes.error.message);
        if (reports.error) throw new Error(reports.error.message);
        if (communities.error) throw new Error(communities.error.message);

        return {
            users: users.data || [],
            experts: experts.data || [],
            posts: posts.data || [],
            comments: comments.data || [],
            votes: votes.data || [],
            reports: reports.data || [],
            communities: communities.data || [],
        };
    },

}